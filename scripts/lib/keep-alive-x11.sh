#!/usr/bin/env bash
# Monitor sesi CRD untuk varian X11 (GNOME 24.04 / Cinnamon 26).
# Varian Wayland memakai scripts/wayland/16-keep-alive.sh yang punya
# pemeriksaan compositor/portal tambahan.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=logging.sh
source "$SCRIPT_DIR/logging.sh"
# shellcheck source=healthcheck.sh
source "$SCRIPT_DIR/healthcheck.sh"

KEEPALIVE_SESSION_PROC="${KEEPALIVE_SESSION_PROC:-gnome-shell}"
KEEPALIVE_DESKTOP_LABEL="${KEEPALIVE_DESKTOP_LABEL:-X11}"
HC_SESSION_PROC="$KEEPALIVE_SESSION_PROC"
HC_WAYLAND=0
if [ -n "${GITHUB_WORKSPACE:-}" ]; then
  HC_LOG="$GITHUB_WORKSPACE/artifacts/health.jsonl"
else
  HC_LOG="${CI_LOG_DIR:-/tmp/ci-logs}/health.jsonl"
fi
export HC_SESSION_PROC HC_WAYLAND HC_LOG

RUNNER_UID=$(id -u runner)
JOB_START="${JOB_START_EPOCH:-$(date +%s)}"
JOB_LIMIT=$(( 360 * 60 ))
GRACE=60
INTERVAL=300
HEARTBEAT_EVERY=6
RESTART_MIN_GAP=120
RESTARTS=0
SHELL_MISS=0
CYCLE=0
LAST_RESTART=0
LAST_SESSION_PID=""
CRASH_DIR="/run/user/$RUNNER_UID/crd_crashpad/completed"
LAST_CRASH_COUNT="$(find "$CRASH_DIR" -maxdepth 1 -name '*.dmp' 2>/dev/null | wc -l | tr -d ' ' || true)"

step "LIVE" "Session monitor ($KEEPALIVE_DESKTOP_LABEL)"
ok "Chrome Remote Desktop berjalan ($KEEPALIVE_DESKTOP_LABEL)"
kv "Akses" "https://remotedesktop.google.com/access"
kv "Pengguna" "runner"
kv "Monitor" "cek tiap $(( INTERVAL / 60 )) menit · heartbeat tiap $(( INTERVAL * HEARTBEAT_EVERY / 60 )) menit"
kv "Health log" "$HC_LOG"
warn "Jangan batalkan workflow selama sesi digunakan"

while :; do
  NOW=$(date +%s)
  ELAPSED=$(( NOW - JOB_START ))
  REMAIN=$(( JOB_LIMIT - GRACE - ELAPSED ))
  INCIDENT=0
  NEED_RESTART=0
  REASON=""

  if [ "$REMAIN" -le 0 ]; then
    info "Batas job tercapai (elapsed $(( ELAPSED / 60 )) menit) · monitor berakhir"
    break
  fi

  # ---- 1. Snapshot komponen sesi ----
  if systemctl is-active --quiet chrome-remote-desktop@runner 2>/dev/null; then
    HOST_STATE="active"
  else
    HOST_STATE="inactive"
    NEED_RESTART=1
    REASON="chrome-remote-desktop@runner tidak aktif"
  fi

  SESSION_PID="$(pgrep -u runner -x "$KEEPALIVE_SESSION_PROC" 2>/dev/null | head -n1 || true)"
  if [ -n "$SESSION_PID" ]; then
    SESSION_STATE="active"
  else
    SESSION_STATE="inactive"
  fi

  # ---- 2. Proses sesi berubah (crash + respawn) ----
  if [ -n "$LAST_SESSION_PID" ] && [ -n "$SESSION_PID" ] && [ "$SESSION_PID" != "$LAST_SESSION_PID" ]; then
    INCIDENT=1
    warn "Proses $KEEPALIVE_SESSION_PROC restart (PID ${LAST_SESSION_PID} -> ${SESSION_PID}) · gejala layar hitam"
  fi
  LAST_SESSION_PID="$SESSION_PID"

  # ---- 3. Crash host CRD (dump baru) ----
  CRASH_COUNT="$(find "$CRASH_DIR" -maxdepth 1 -name '*.dmp' 2>/dev/null | wc -l | tr -d ' ' || true)"
  if [ "${CRASH_COUNT:-0}" -gt "${LAST_CRASH_COUNT:-0}" ]; then
    INCIDENT=1
    warn "Host CRD crash · dump ${LAST_CRASH_COUNT:-0} -> ${CRASH_COUNT}"
    sudo journalctl -u chrome-remote-desktop@runner -n 80 --no-pager 2>/dev/null || true
    if [ $(( NOW - LAST_RESTART )) -ge "$RESTART_MIN_GAP" ]; then
      NEED_RESTART=1
      REASON="crash dump baru"
    fi
  fi
  LAST_CRASH_COUNT="$CRASH_COUNT"

  # ---- 4. Sesi hilang: beri 2 cek berturut-turut sebelum restart ----
  if [ "$SESSION_STATE" != "active" ]; then
    INCIDENT=1
    SHELL_MISS=$(( SHELL_MISS + 1 ))
    warn "Proses $KEEPALIVE_SESSION_PROC tidak terlihat (${SHELL_MISS}x berturut-turut)"
    if [ "$SHELL_MISS" -ge 2 ]; then
      NEED_RESTART=1
      REASON="$KEEPALIVE_SESSION_PROC hilang $SHELL_MISS cek berturut-turut"
    fi
  else
    SHELL_MISS=0
  fi

  # ---- 5. Restart host CRD (rate-limited) ----
  if [ "$NEED_RESTART" -eq 1 ]; then
    if [ $(( NOW - LAST_RESTART )) -ge "$RESTART_MIN_GAP" ]; then
      RESTARTS=$(( RESTARTS + 1 ))
      LAST_RESTART=$NOW
      warn "Restart chrome-remote-desktop@runner (ke-${RESTARTS}): $REASON"
      sudo systemctl restart chrome-remote-desktop@runner 2>/dev/null || \
        sudo systemctl start chrome-remote-desktop@runner 2>/dev/null || true
      sleep 5
    else
      info "Restart terakhir baru saja terjadi · menunggu siklus berikutnya"
    fi
  fi

  if systemctl is-active --quiet chrome-remote-desktop@runner 2>/dev/null; then
    HOST_NOW="active"
  else
    HOST_NOW="inactive"
    INCIDENT=1
    warn "Host CRD masih tidak aktif · coba lagi pada siklus berikutnya"
  fi

  # ---- 6. Healthcheck JSONL + peringatan resource ----
  healthcheck_append

  if [ "$INCIDENT" -eq 1 ] || [ $(( CYCLE % HEARTBEAT_EVERY )) -eq 0 ]; then
    healthcheck_warn
    printf '  %s%s%s  up %sm · sisa ~%sm · host %s · %s %s (pid %s) · restart %sx\n' \
      "$C_D" "$(date +%H:%M)" "$C_N" \
      "$(( ELAPSED / 60 ))" "$(( REMAIN / 60 ))" "$HOST_NOW" \
      "$KEEPALIVE_SESSION_PROC" "$SESSION_STATE" "${SESSION_PID:-?}" "$RESTARTS"
  fi
  CYCLE=$(( CYCLE + 1 ))

  SLEEP_NOW="$INTERVAL"
  if [ "$SLEEP_NOW" -gt "$REMAIN" ]; then
    SLEEP_NOW="$REMAIN"
  fi
  sleep "$SLEEP_NOW"
done

echo ""
ok "Sesi CRD dijaga sampai akhir batas job"
kv "Restart host" "${RESTARTS}x"
kv "Akses" "https://remotedesktop.google.com/access (user: runner)"
