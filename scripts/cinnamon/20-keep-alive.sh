#!/usr/bin/env bash
# Extracted 1:1 from .github/workflows/cinnamon.yml -- step: Keep Alive
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

C_CYAN='\033[1;36m'; C_GREEN='\033[1;32m'; C_YELLOW='\033[1;33m'; C_NC='\033[0m'

# X11 sesi Cinnamon dijalankan CRD sebagai child process (bukan unit
# systemd user seperti gnome-shell di varian GNOME). Jadi yang dipantau:
#   1. service chrome-remote-desktop@runner (host CRD);
#   2. proses `cinnamon` (Muffin/compositor) dan `cinnamon-session-binary`;
#   3. crash dump host CRD di crashpad (host bisa crash walau service
#      terlihat "active" -> client hanya melihat layar hitam).
RUNNER_UID="$(id -u runner 2>/dev/null || echo 1001)"
CRASH_DIR="/run/user/$RUNNER_UID/crd_crashpad/completed"

# Hitung sisa waktu dari batas job 360 menit, bukan sleep 21600 fix.
# Install + tunggu form web + verify memakan waktu, jadi sleep fix
# akan menabrak timeout job dan mematikan sesi lebih cepat dari 6 jam.
JOB_START="${JOB_START_EPOCH:-$(date +%s)}"
JOB_LIMIT=$(( 360 * 60 ))   # samakan dengan timeout-minutes: 360
GRACE=120                   # ruang cleanup + final sync state OpenCode
INTERVAL=300                # heartbeat + health check tiap 5 menit
RESTART_MIN_GAP=120         # anti tight-loop: min jeda antar restart
RESTARTS=0                  # jumlah restart daemon CRD
SESSION_MISS=0              # cek sesi Cinnamon hilang berturut-turut
LAST_RESTART=0              # epoch restart terakhir
LAST_CINNAMON_PID=""
LAST_CRASH_COUNT="$(find "$CRASH_DIR" -maxdepth 1 -name '*.dmp' 2>/dev/null | wc -l | tr -d ' ' || true)"
LAST_CRASH_COUNT="${LAST_CRASH_COUNT:-0}"

SYNC_SCRIPT="$SCRIPT_DIR/21-sync-opencode-state.sh"
SYNC_INTERVAL="${OPENCODE_SYNC_INTERVAL:-300}"
SYNC_PID=""

stop_sync_daemon() {
  local pid="${SYNC_PID:-}"
  [ -n "$pid" ] || return 0
  if kill -0 "$pid" 2>/dev/null; then
    kill -TERM "$pid" 2>/dev/null || true
    local i
    for i in $(seq 1 20); do
      kill -0 "$pid" 2>/dev/null || break
      sleep 1
    done
    if kill -0 "$pid" 2>/dev/null; then
      kill -KILL "$pid" 2>/dev/null || true
    fi
  fi
  wait "$pid" 2>/dev/null || true
  SYNC_PID=""
}
trap stop_sync_daemon EXIT

get_cinnamon_pid() {
  pgrep -u runner -x cinnamon 2>/dev/null | head -n 1 || true
}

get_session_pid() {
  pgrep -u runner -f '[c]innamon-session-binary --session cinnamon' 2>/dev/null | head -n 1 || true
}

echo ""
echo "=============================================================="
echo -e "${C_GREEN}  [OK] CHROME REMOTE DESKTOP IS RUNNING${C_NC}"
echo "=============================================================="
echo -e "  ${C_YELLOW}[INFO] Keep-alive: monitor tiap ${INTERVAL}s sampai batas job 360 menit. Jangan cancel workflow.${C_NC}"
echo -e "  [INFO] Access : https://remotedesktop.google.com/access"
echo -e "  [INFO] User   : runner"
echo "=============================================================="

if [ -n "${SESSION_STATE_PASSPHRASE:-}" ] && [ -n "${SESSION_BACKUP_TOKEN:-}" ] && [ -f "$SYNC_SCRIPT" ]; then
  bash "$SYNC_SCRIPT" --loop --interval "$SYNC_INTERVAL" &
  SYNC_PID=$!
  echo -e "  ${C_YELLOW}[INFO] Sync state OpenCode aktif tiap ${SYNC_INTERVAL}s (PID ${SYNC_PID}).${C_NC}"
else
  echo -e "  ${C_YELLOW}[INFO] Sync state OpenCode dilewati (secret state belum diset).${C_NC}"
fi

while :; do
  NOW=$(date +%s)
  ELAPSED=$(( NOW - JOB_START ))
  REMAIN=$(( JOB_LIMIT - GRACE - ELAPSED ))

  if [ "$REMAIN" -le 0 ]; then
    echo -e "  [INFO] Batas job tercapai (elapsed $((ELAPSED / 60)) menit). Keep-alive berakhir."
    break
  fi

  NEED_RESTART=0
  REASON=""
  RESTARTED=0

  # ---- 1. Crash host CRD (dump baru di crashpad) ----
  CRASH_COUNT="$(find "$CRASH_DIR" -maxdepth 1 -name '*.dmp' 2>/dev/null | wc -l | tr -d ' ' || true)"
  CRASH_COUNT="${CRASH_COUNT:-0}"
  if [ "$CRASH_COUNT" -gt "$LAST_CRASH_COUNT" ]; then
    NEED_RESTART=1
    REASON="${REASON:+$REASON; }host CRD crash (dump ${LAST_CRASH_COUNT} -> ${CRASH_COUNT})"
    echo "::warning::Crash host CRD terdeteksi (dump ${LAST_CRASH_COUNT} -> ${CRASH_COUNT}); client dapat melihat layar hitam."
    echo -e "  ${C_YELLOW}[WARN] Host CRD crash · client dapat melihat layar hitam${C_NC}"
    ls -lt "$CRASH_DIR" 2>/dev/null | head -n 5 || true
    echo "::group::Insiden · journal chrome-remote-desktop@runner (60 baris terakhir)"
    sudo journalctl -u chrome-remote-desktop@runner -n 60 --no-pager 2>/dev/null || true
    echo "::endgroup::"
  fi

  # ---- 2. Snapshot proses sesi Cinnamon ----
  CINNAMON_PID="$(get_cinnamon_pid)"
  SESSION_PID="$(get_session_pid)"

  if ! systemctl is-active --quiet chrome-remote-desktop@runner 2>/dev/null; then
    NEED_RESTART=1
    REASON="${REASON:+$REASON; }chrome-remote-desktop@runner tidak aktif"
    SESSION_MISS=0
    LAST_CINNAMON_PID=""
  else
    if [ -z "$CINNAMON_PID" ] || [ -z "$SESSION_PID" ]; then
      # Beri 2 cek berturut-turut supaya respawn alami oleh
      # cinnamon-session tidak terburu-buru di-restart paksa.
      SESSION_MISS=$(( SESSION_MISS + 1 ))
      echo -e "  ${C_YELLOW}[WARN] Sesi Cinnamon tidak lengkap (cinnamon PID: ${CINNAMON_PID:-?}, session PID: ${SESSION_PID:-?}) ${SESSION_MISS}x berturut-turut.${C_NC}"
      if [ "$SESSION_MISS" -le 1 ]; then
        echo "::group::Insiden · proses Cinnamon/sesi"
        pgrep -a -u runner -x cinnamon || true
        pgrep -a -u runner -f '[c]innamon-session-binary --session cinnamon' || true
        pgrep -a -u runner -x Xorg || true
        echo "::endgroup::"
      fi
      if [ "$SESSION_MISS" -ge 2 ]; then
        NEED_RESTART=1
        REASON="${REASON:+$REASON; }sesi Cinnamon mati ${SESSION_MISS} cek berturut-turut"
      fi
    else
      SESSION_MISS=0
    fi

    # PID cinnamon berubah tanpa sempat hilang = crash + respawn cepat.
    # Catat sebagai insiden (tanpa restart paksa) agar terlihat di log.
    if [ -n "$LAST_CINNAMON_PID" ] && [ -n "$CINNAMON_PID" ] && [ "$CINNAMON_PID" != "$LAST_CINNAMON_PID" ]; then
      echo "::warning::Cinnamon restart di tengah sesi (PID ${LAST_CINNAMON_PID} -> ${CINNAMON_PID})."
      echo -e "  ${C_YELLOW}[WARN] Cinnamon PID berubah: ${LAST_CINNAMON_PID} → ${CINNAMON_PID}${C_NC}"
      echo "::group::Insiden · journal chrome-remote-desktop@runner (40 baris terakhir)"
      sudo journalctl -u chrome-remote-desktop@runner -n 40 --no-pager 2>/dev/null || true
      echo "::endgroup::"
    fi
    LAST_CINNAMON_PID="$CINNAMON_PID"
  fi

  # ---- 3. Restart chrome-remote-desktop@runner (rate-limited) ----
  if [ "$NEED_RESTART" -eq 1 ]; then
    echo -e "  ${C_YELLOW}[WARN] ${REASON}.${C_NC}"
    if [ $(( NOW - LAST_RESTART )) -ge "$RESTART_MIN_GAP" ]; then
      RESTARTS=$(( RESTARTS + 1 ))
      LAST_RESTART=$NOW
      RESTARTED=1
      echo -e "  ${C_YELLOW}[INFO] Restart chrome-remote-desktop@runner (ke-${RESTARTS})...${C_NC}"
      sudo systemctl restart chrome-remote-desktop@runner 2>/dev/null || \
        sudo systemctl start chrome-remote-desktop@runner 2>/dev/null || true
      sleep 5
      SESSION_MISS=0
      LAST_CINNAMON_PID=""
      CINNAMON_PID="$(get_cinnamon_pid)"
      SESSION_PID="$(get_session_pid)"
    else
      echo -e "  ${C_YELLOW}[INFO] Restart terbaru baru saja terjadi; tunggu siklus berikutnya.${C_NC}"
    fi
  fi

  # Simpan jumlah dump hanya bila sudah ditangani (restart) atau tidak ada
  # dump baru; bila restart sempat tertahan rate-limit, siklus berikutnya
  # akan mendeteksi dump yang sama dan mencoba lagi.
  if [ "$CRASH_COUNT" -le "$LAST_CRASH_COUNT" ] || [ "$RESTARTED" -eq 1 ]; then
    LAST_CRASH_COUNT="$CRASH_COUNT"
  fi

  # ---- 4. Konfirmasi status setelah (potensi) restart ----
  if systemctl is-active --quiet chrome-remote-desktop@runner 2>/dev/null; then
    HOST_STATE="active"
    echo -e "  ${C_GREEN}[OK] chrome-remote-desktop@runner aktif.${C_NC}"
  else
    HOST_STATE="inactive"
    echo -e "  ${C_YELLOW}[WARN] chrome-remote-desktop@runner masih tidak aktif; akan dicoba lagi siklus berikutnya.${C_NC}"
  fi

  # ---- 5. Heartbeat tiap siklus (5 menit) ----
  echo -e "  ${C_CYAN}[HEARTBEAT]${C_NC} up $(( ELAPSED / 60 ))m | sisa ~$(( REMAIN / 60 ))m | host ${HOST_STATE} | cinnamon ${CINNAMON_PID:-?} | session ${SESSION_PID:-?} | restart CRD: ${RESTARTS}x"

  # ---- 6. Tidur satu interval (tidak melebihi sisa waktu) ----
  SLEEP_NOW="$INTERVAL"
  if [ "$SLEEP_NOW" -gt "$REMAIN" ]; then
    SLEEP_NOW="$REMAIN"
  fi
  sleep "$SLEEP_NOW"
done

stop_sync_daemon
if [ -n "${SESSION_STATE_PASSPHRASE:-}" ] && [ -n "${SESSION_BACKUP_TOKEN:-}" ] && [ -f "$SYNC_SCRIPT" ]; then
  echo -e "  ${C_YELLOW}[INFO] Final sync state OpenCode sebelum job berakhir...${C_NC}"
  if ! timeout 80 bash "$SYNC_SCRIPT" --final; then
    echo "::warning::Final sync state OpenCode gagal/timeout; snapshot periodik terakhir tetap tersimpan."
  fi
else
  echo -e "  [INFO] Final sync state OpenCode dilewati (secret state belum diset).${C_NC}"
fi

echo ""
echo "=============================================================="
echo -e "  ${C_GREEN}[INFO] Sesi CRD dijaga sampai akhir batas job.${C_NC}"
echo -e "  [INFO] Total restart daemon CRD : ${RESTARTS}x"
echo -e "  [INFO] Connect  : https://remotedesktop.google.com/access (user: runner)"
echo "=============================================================="
