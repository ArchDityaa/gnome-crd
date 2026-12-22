#!/usr/bin/env bash
# Extracted 1:1 from .github/workflows/cinnamon.yml -- step: Authorize & Register Chrome Remote Desktop (Web UI)
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
source "$REPO_ROOT/scripts/lib/crd-tunnel.sh"

C_CYAN='\033[1;36m'; C_GREEN='\033[1;32m'; C_YELLOW='\033[1;33m'; C_RED='\033[1;31m'; C_NC='\033[0m'

echo ""
echo "------------------------------------------------------------"
echo -e "${C_CYAN}[STEP 17/19] AUTHORIZE & REGISTER CHROME REMOTE DESKTOP${C_NC}"
echo "------------------------------------------------------------"

STATE_DIR=/tmp/crd-web-auth
SERVER="$GITHUB_WORKSPACE/scripts/crd-web-auth.py"
PORT=8787
TIMEOUT_MINUTES=30

# Branding form web + nama device CRD (dipakai scripts/crd-web-auth.py).
export CRD_WEB_DESKTOP="Cinnamon"
export CRD_WEB_DEVICE="cinnamon"

# Mode publik: URL form (token di fragmen #) dan kunci E2E terbaca siapa pun
# di log/Job Summary publik, sehingga sesi bisa dibajak. Risiko sudah
# dikonfirmasi user lewat input "confirm_public" di workflow. Mitigasi:
#   - window otorisasi dipangkas 30 -> 15 menit,
#   - PIN default ditolak (lihat cek CRD_PIN di bawah),
#   - banner peringatan ekstra di log + Job Summary (announce_url).
REPO_PUBLIC="${REPO_PUBLIC:-false}"
if [ "$REPO_PUBLIC" = "true" ]; then
  TIMEOUT_MINUTES=15
  echo -e "${C_YELLOW}[INFO] Mode publik: window otorisasi dipangkas jadi ${TIMEOUT_MINUTES} menit.${C_NC}"
fi

if [ ! -f "$SERVER" ]; then
  echo -e "${C_RED}[FAIL] scripts/crd-web-auth.py tidak ditemukan (checkout gagal).${C_NC}"
  exit 1
fi

# Mode publik: PIN default 123456 terlalu mudah ditebak bila URL form dan
# kunci E2E bocor. Wajib secret CRD_PIN non-default sebelum server dinyalakan.
if [ "$REPO_PUBLIC" = "true" ]; then
  if [ -z "${CRD_PIN:-}" ] || [ "${CRD_PIN:-}" = "123456" ]; then
    echo -e "${C_RED}[FAIL] Mode publik menuntut CRD_PIN non-default.${C_NC}"
    echo -e "${C_RED}  Buat secret CRD_PIN (min. 6 digit, bukan 123456) di${C_NC}"
    echo -e "${C_RED}  Settings > Secrets and variables > Actions, lalu re-run.${C_NC}"
    exit 1
  fi
  echo -e "${C_YELLOW}[INFO] Mode publik: CRD_PIN non-default terverifikasi.${C_NC}"
fi

rm -rf "$STATE_DIR"
mkdir -p "$STATE_DIR"
chmod 700 "$STATE_DIR"

CRD_WEB_TOKEN="$(openssl rand -hex 16)"
CRD_WEB_E2E_KEY="$(python3 -c 'import base64,secrets;print(base64.b32encode(secrets.token_bytes(10)).decode().rstrip("="))')"
export CRD_WEB_STATE="$STATE_DIR"
export CRD_WEB_PORT="$PORT"
export CRD_WEB_TOKEN
export CRD_WEB_E2E_KEY
CRD_WEB_HEALTH_NONCE="$(openssl rand -hex 16)"
export CRD_WEB_HEALTH_NONCE
export CRD_WEB_PUBLIC="$REPO_PUBLIC"
TOKEN="$CRD_WEB_TOKEN"
E2E_KEY_DISPLAY="${CRD_WEB_E2E_KEY:0:4}-${CRD_WEB_E2E_KEY:4:4}-${CRD_WEB_E2E_KEY:8:4}-${CRD_WEB_E2E_KEY:12:4}"
DEADLINE=$(( $(date +%s) + TIMEOUT_MINUTES * 60 ))

python3 "$SERVER" set-status waiting \
  "Menunggu perintah Chrome Remote Desktop..." --deadline "$DEADLINE"

echo -e "${C_YELLOW}[INFO] Starting form server on 127.0.0.1:$PORT ...${C_NC}"
python3 "$SERVER" > "$STATE_DIR/server.log" 2>&1 &
SERVER_PID=$!
sleep 1
if ! kill -0 "$SERVER_PID" 2>/dev/null; then
  echo -e "${C_RED}[FAIL] Server form gagal start.${C_NC}"
  cat "$STATE_DIR/server.log" || true
  exit 1
fi

CLOUDFLARED=/tmp/cloudflared
if [ ! -x "$CLOUDFLARED" ]; then
  echo -e "${C_YELLOW}[INFO] Downloading cloudflared...${C_NC}"
  curl -fsSL --retry 3 --retry-delay 2 \
    -o "$CLOUDFLARED" \
    https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64
  chmod +x "$CLOUDFLARED"
fi

TUNNEL_RESTARTS=0
crd_tunnel_init


stop_process() {
  local pid="$1"
  local _i
  [ -z "$pid" ] && return 0
  kill "$pid" 2>/dev/null || true
  for _i in {1..10}; do
    kill -0 "$pid" 2>/dev/null || return 0
    sleep 0.1
  done
  kill -9 "$pid" 2>/dev/null || true
}

cleanup_tunnel() {
  crd_tunnel_cleanup
}

cleanup() {
  cleanup_tunnel
  stop_process "$SERVER_PID"
}
trap cleanup EXIT

announce_url() {
  local index role provider latency
  crd_tunnel_prune_dead
  echo ""
  echo "=============================================================="
  echo -e "${C_GREEN}      [OK] FORM OTORISASI SIAP${C_NC}"
  echo "=============================================================="
  if [ "$REPO_PUBLIC" = "true" ]; then
    echo -e "${C_RED}      [WARN] MODE PUBLIK: URL + kunci E2E terbaca siapa pun di log/Summary.${C_NC}"
    echo -e "${C_RED}      [WARN] Siapa pun bisa membajak sesi Anda. Jangan bagikan URL/kunci.${C_NC}"
  fi
  for index in "${!CRD_TUNNEL_URLS[@]}"; do
    role="cadangan"; [ "${CRD_TUNNEL_PRIMARY:-}" = "${CRD_TUNNEL_URLS[$index]}" ] && role="utama"
    provider="${CRD_TUNNEL_PROVIDERS[$index]:-tunnel}"
    latency="-"; [ -n "${CRD_TUNNEL_LATENCY[$index]:-}" ] && latency="${CRD_TUNNEL_LATENCY[$index]}"
    echo -e "      [INFO] URL $role ($provider, ${latency} ms) : ${CRD_TUNNEL_URLS[$index]}/#${TOKEN}"
  done
  echo -e "      [INFO] Kunci E2E : ${E2E_KEY_DISPLAY}"
  echo -e "      [INFO] Batas : ${TIMEOUT_MINUTES} menit"
  echo ""
  echo "      Langkah:"
  echo "      1. Buka URL di atas (token ada setelah # dan tidak dikirim ke tunnel)."
  echo "         Salin Kunci E2E dari log ini; masukkan ke form sebelum submit."
  echo "         Form juga menampilkan jalur cadangan yang sehat bila tersedia."
  echo "      2. Buka https://remotedesktop.google.com/headless di tab lain,"
  echo "         login, Begin -> Next -> Authorize."
  echo "      3. Copy SELURUH perintah Debian Linux, paste ke form, masukkan kunci E2E, submit."
  echo "=============================================================="
  echo ""
  for index in "${!CRD_TUNNEL_URLS[@]}"; do
    echo "::notice title=CRD Authorization::Buka ${CRD_TUNNEL_URLS[$index]}/#${TOKEN} (kunci E2E: ${E2E_KEY_DISPLAY}) lalu paste perintah Chrome Remote Desktop."
  done
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    if [ "$REPO_PUBLIC" = "true" ]; then
      {
        echo "> [!CAUTION]"
        echo "> **MODE PUBLIK — RISIKO DITANGGUNG SENDIRI.** URL dan kunci E2E di bawah"
        echo "> terbaca siapa pun di log/Job Summary publik. Orang lain bisa membajak"
        echo "> sesi Anda. Jangan bagikan URL/kunci; tutup tab form setelah selesai."
        echo ""
      } >> "$GITHUB_STEP_SUMMARY"
    fi
    {
      echo "## 🔐 Otorisasi Chrome Remote Desktop"
      echo ""
      echo "Desktop sudah siap. Buka URL berikut, masukkan kunci E2E di form, lalu"
      echo "paste perintah dari <https://remotedesktop.google.com/headless> (berlaku ±${TIMEOUT_MINUTES} menit):"
      echo ""
      for index in "${!CRD_TUNNEL_URLS[@]}"; do
        role="cadangan"; [ "${CRD_TUNNEL_PRIMARY:-}" = "${CRD_TUNNEL_URLS[$index]}" ] && role="utama"
        provider="${CRD_TUNNEL_PROVIDERS[$index]:-tunnel}"
        latency="-"; [ -n "${CRD_TUNNEL_LATENCY[$index]:-}" ] && latency="${CRD_TUNNEL_LATENCY[$index]}"
        echo "- **URL $role ($provider, ${latency} ms):** <${CRD_TUNNEL_URLS[$index]}/#${TOKEN}>"
      done
      echo ""
      echo "**Kunci enkripsi E2E:** \`${E2E_KEY_DISPLAY}\` — masukkan di form sebelum submit."
      echo ""
      echo "_Token ada di fragmen # URL (tidak dikirim ke tunnel) dan perintah dienkripsi E2E di browser sebelum dikirim._"
    } >> "$GITHUB_STEP_SUMMARY"
  fi
}

register_command() {
  local cmd="$1"
  local attempt rc
  local clean
  # Server sudah membangun ulang perintah dalam bentuk kanonik. Tetap
  # validasi ulang di sini sebagai defense-in-depth sebelum `bash -c`.
  local canonical_re='^DISPLAY= /opt/google/chrome-remote-desktop/start-host --code="[A-Za-z0-9._~+/%=:-]{8,2048}" --redirect-url="https://remotedesktop.google.com/_/oauthredirect"$'

  clean="$(printf '%s' "$cmd" | tr -d '\r' | sed 's/[[:space:]]*$//')"
  echo "::add-mask::$clean"

  if ! printf '%s\n' "$clean" | grep -qE "$canonical_re"; then
    echo -e "${C_RED}[FAIL] Format perintah tidak valid.${C_NC}"
    return 1
  fi
  clean="$clean --name=\"cinnamon\""

  echo -e "${C_YELLOW}[INFO] Registering host as user 'runner' (retry 3x jika OAuth transien)...${C_NC}"
  rc=1
  for attempt in 1 2 3; do
    python3 "$SERVER" set-status registering \
      "Mendaftarkan perangkat... (percobaan ${attempt}/3)" --attempts "$attempt" || true
    echo -e "${C_YELLOW}[INFO] Registration attempt ${attempt}/3 ...${C_NC}"
    if sudo -u runner \
      env CRD_PIN="$CRD_PIN" \
      bash -c "$clean --pin=\"$CRD_PIN\""; then
      rc=0
      break
    fi
    if [ "$attempt" -lt 3 ]; then
      echo -e "${C_YELLOW}[WARN] Registrasi gagal (mungkin kode single-use kadaluarsa/terpakai, atau error transien). Retry dalam $((attempt * 5))s...${C_NC}"
      sleep $((attempt * 5))
    fi
  done
  return "$rc"
}

RESULT=""
ANNOUNCED_SIG=""
ANNOUNCED_PRIMARY=""

if ! crd_tunnel_ensure_public ""; then
  echo -e "${C_RED}[FAIL] Tunnel publik tidak lolos verifikasi.${C_NC}"
  crd_tunnel_print_logs
  python3 "$SERVER" set-status failed \
    "Tunnel publik gagal dibuat. Jalankan ulang workflow." \
    --error "Semua provider tunnel gagal dibuat/diverifikasi publik" || true
  exit 1
else
  DEADLINE=$(( $(date +%s) + TIMEOUT_MINUTES * 60 ))
  python3 "$SERVER" set-status waiting \
    "Menunggu perintah Chrome Remote Desktop..." --deadline "$DEADLINE" || true
  announce_url
  ANNOUNCED_SIG="$(crd_tunnel_signature)"
  ANNOUNCED_PRIMARY="$(crd_tunnel_primary_url)"

  echo -e "${C_YELLOW}[INFO] Menunggu perintah dari form web (maks ${TIMEOUT_MINUTES} menit)...${C_NC}"

  while [ "$(date +%s)" -lt "$DEADLINE" ]; do
    # Cek ringan tanpa spawn proses Python tiap 2 detik.
    if grep -q '"state": "success"' "$STATE_DIR/status.json" 2>/dev/null; then
      RESULT=success
      break
    fi

    if [ -f "$STATE_DIR/command" ]; then
      if mv "$STATE_DIR/command" "$STATE_DIR/command.processing" 2>/dev/null; then
        SUBMITTED="$(cat "$STATE_DIR/command.processing" 2>/dev/null || true)"
        echo -e "${C_GREEN}[OK] Perintah diterima dari form web.${C_NC}"
        if register_command "$SUBMITTED"; then
          rm -f "$STATE_DIR/command.processing"
          RESULT=success
          break
        fi
        rm -f "$STATE_DIR/command.processing"
        python3 "$SERVER" set-status failed \
          "Registrasi gagal. Ambil kode BARU di halaman headless lalu submit lagi." \
          --error "Kode OAuth kemungkinan sudah terpakai/kadaluarsa, atau error jaringan. Detail ada di log workflow." || true
        echo -e "${C_YELLOW}[WARN] Registrasi gagal; menunggu kode baru dari form (tanpa re-run).${C_NC}"
      fi
    fi

    CURRENT_SIG="$(crd_tunnel_signature)"
    CURRENT_PRIMARY="$(crd_tunnel_primary_url)"
    if [ -n "$CURRENT_PRIMARY" ] && [ "$CURRENT_PRIMARY" != "$ANNOUNCED_PRIMARY" ]; then
      if crd_tunnel_load; then
        DEADLINE=$(( $(date +%s) + TIMEOUT_MINUTES * 60 ))
        python3 "$SERVER" set-status waiting \
          "Menunggu perintah Chrome Remote Desktop..." --deadline "$DEADLINE" || true
        ANNOUNCED_PRIMARY="$CURRENT_PRIMARY"
        ANNOUNCED_SIG="$(crd_tunnel_signature)"
        echo -e "${C_YELLOW}[WARN] Jalur utama tunnel berubah; URL baru diumumkan.${C_NC}"
        announce_url
      fi
    elif [ -n "$CURRENT_SIG" ] && [ "$CURRENT_SIG" != "$ANNOUNCED_SIG" ]; then
      if crd_tunnel_load; then
        ANNOUNCED_SIG="$(crd_tunnel_signature)"
        echo "  [INFO] Jalur tunnel publik diperbarui."
        announce_url
      fi
    fi

    # Restart tunnel manager kalau mati (URL publik akan berubah).
    if ! crd_tunnel_any_alive; then
      TUNNEL_RESTARTS=$((TUNNEL_RESTARTS + 1))
      echo -e "${C_YELLOW}[WARN] Tunnel berhenti. Restart ${TUNNEL_RESTARTS}/3...${C_NC}"
      if [ "$TUNNEL_RESTARTS" -gt 3 ] || ! crd_tunnel_ensure_public ""; then
        python3 "$SERVER" set-status failed \
          "Tunnel bermasalah. Jalankan ulang workflow." \
          --error "manager tunnel berhenti berulang kali" || true
        echo -e "${C_RED}[FAIL] Tunnel tidak bisa dipertahankan.${C_NC}"
        exit 1
      fi
      DEADLINE=$(( $(date +%s) + TIMEOUT_MINUTES * 60 ))
      python3 "$SERVER" set-status waiting \
        "Menunggu perintah Chrome Remote Desktop..." --deadline "$DEADLINE" || true
      announce_url
      ANNOUNCED_SIG="$(crd_tunnel_signature)"
      ANNOUNCED_PRIMARY="$(crd_tunnel_primary_url)"
    fi

    sleep 2
  done

  if [ "$RESULT" != "success" ]; then
    python3 "$SERVER" set-status timeout \
      "Waktu tunggu ${TIMEOUT_MINUTES} menit habis. Jalankan ulang workflow." \
      --error "Tidak ada perintah valid yang diterima" || true
    echo ""
    echo -e "${C_RED}[FAIL] Tidak ada perintah dari form dalam ${TIMEOUT_MINUTES} menit.${C_NC}"
    echo -e "${C_RED}  Re-run workflow ini; cache .deb membuat re-run jauh lebih cepat.${C_NC}"
    exit 1
  fi
fi

python3 "$SERVER" set-status success \
  "Berhasil! Buka https://remotedesktop.google.com/access dan pilih device 'cinnamon'." || true
echo -e "${C_GREEN}[OK] Perintah berhasil didaftarkan.${C_NC}"

# Beri browser window polling yang memadai sebelum tunnel dimatikan
# (interval polling form 2-10s + jeda warm-up jaringan).
sleep 20
cleanup_tunnel
echo -e "${C_YELLOW}[INFO] Form otorisasi ditutup.${C_NC}"

# Fallback: `start-host` mencoba `sudo`/`pkexec systemctl enable --now
# chrome-remote-desktop@<user>`. Tapi tanpa TTY (seperti di runner
# ini, stdin diarahkan ke /dev/null) metode itu bisa gagal senyap,
# sehingga host terdaftar tapi service tidak pernah jalan. Pastikan
# di sini supaya device langsung bisa di-connect.
echo -e "${C_YELLOW}[INFO] Memastikan chrome-remote-desktop@runner.service aktif...${C_NC}"
sudo systemctl enable chrome-remote-desktop@runner >/dev/null 2>&1 || true
sudo systemctl start chrome-remote-desktop@runner >/dev/null 2>&1 || true
sleep 2
if systemctl is-active --quiet chrome-remote-desktop@runner; then
  echo -e "${C_GREEN}[OK] chrome-remote-desktop@runner aktif.${C_NC}"
else
  echo -e "${C_YELLOW}[WARN] chrome-remote-desktop@runner belum aktif; cukup connect sekali dari https://remotedesktop.google.com/access, service akan autostart.${C_NC}"
fi

echo ""
echo "=============================================================="
echo -e "${C_GREEN}      [OK] CHROME REMOTE DESKTOP READY${C_NC}"
echo "=============================================================="
echo -e "      [INFO] Access    : https://remotedesktop.google.com/access"
echo -e "      [INFO] User      : runner"
echo -e "      [INFO] PIN       : default 123456 (or custom via secret CRD_PIN)"
echo "=============================================================="
echo ""
echo "::notice::CRD ready - connect via https://remotedesktop.google.com/access as user runner"
