#!/usr/bin/env bash
# Extracted 1:1 from .github/workflows/gnome24.yml -- step: Install Chrome Remote Desktop
# Adaptasi noble (24.04): CRD >= 159 menuntut libxtst6 >= 2:1.2.5,
# sedangkan noble hanya punya 2:1.2.3 — fallback berjenjang di bawah.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

C_CYAN='\033[1;36m'; C_GREEN='\033[1;32m'; C_YELLOW='\033[1;33m'; C_RED='\033[1;31m'; C_NC='\033[0m'

echo ""
echo "------------------------------------------------------------"
echo -e "${C_CYAN}[STEP 08/19] INSTALL CHROME REMOTE DESKTOP${C_NC}"
echo "------------------------------------------------------------"

echo -e "${C_YELLOW}[INFO] Adding Google CRD repository...${C_NC}"

wget -qO- \
  https://dl.google.com/linux/linux_signing_key.pub \
  | gpg --dearmor \
  | sudo tee /etc/apt/keyrings/google-linux.gpg > /dev/null

echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/google-linux.gpg] http://dl.google.com/linux/chrome-remote-desktop/deb/ stable main" \
  | sudo tee /etc/apt/sources.list.d/chrome-remote-desktop.list > /dev/null

sudo apt-get update

install_crd() {
  local extra=()
  if [ "${1:-}" = "norecommends" ]; then
    extra=(--no-install-recommends)
  fi
  sudo NEEDRESTART_MODE=l DEBIAN_FRONTEND=noninteractive apt-get install -y \
    "${extra[@]}" \
    -o Dpkg::Options::="--force-confdef" \
    -o Dpkg::Options::="--force-confold" \
    -o Dpkg::Use-Pty=0 \
    chrome-remote-desktop
}

# Cari URL .deb libxtst6 dari indeks Packages suite yang lebih baru.
# Path dicari dinamis (tidak di-hardcode) supaya tahan bila versi naik
# (mis. 1.2.6). `resolute` = 26.04 (LTS saat ini); `questing` tetap
# dicoba sebagai fallback karena itu suite yang pertama terverifikasi.
find_libxtst6_deb_url() {
  local suite base url filename
  for suite in resolute questing; do
    for base in \
      "http://azure.archive.ubuntu.com/ubuntu" \
      "http://archive.ubuntu.com/ubuntu"; do
      url="$base/dists/$suite/main/binary-amd64/Packages.gz"
      filename="$(curl -fsSL --retry 3 --connect-timeout 15 --max-time 120 "$url" 2>/dev/null \
        | zcat 2>/dev/null \
        | awk '
            /^Package: libxtst6$/ { found=1; next }
            found && /^$/ { exit }
            found && /^Filename: / { print $2; exit }
          ' || true)"
      if [ -n "$filename" ]; then
        echo "$base/$filename"
        return 0
      fi
    done
  done
  return 1
}

echo -e "${C_YELLOW}[INFO] Installing chrome-remote-desktop...${C_NC}"
if ! install_crd; then
  # ---- Fallback: libxtst6 noble terlalu lama (issue #18) ----
  # CRD 159 menaikkan minimum libxtst6 ke 2:1.2.5; candidate di noble
  # cuma 2:1.2.3. Solusi: pasang libxtst6 dari suite Ubuntu berikutnya
  # secara bedah — satu .deb, soname sama, semua Depends-nya
  # (libc6/libx11-6/libxext6/x11-common) terpenuhi di noble.
  echo -e "${C_YELLOW}[WARN] apt gagal memasang CRD (dep libxtst6 kemungkinan terlalu lama di noble).${C_NC}"
  echo -e "${C_YELLOW}[INFO] Mencari libxtst6 di indeks Ubuntu 26.04 (resolute/questing)...${C_NC}"
  LIBXTST_DEB_URL="$(find_libxtst6_deb_url || true)"
  if [ -z "$LIBXTST_DEB_URL" ]; then
    echo -e "${C_RED}[FAIL] libxtst6 tidak ditemukan di indeks Ubuntu 26.04/questing.${C_NC}"
    exit 1
  fi
  echo -e "${C_YELLOW}[INFO] Mengunduh ${LIBXTST_DEB_URL}...${C_NC}"
  if ! curl -fsSL --retry 3 --connect-timeout 15 -o /tmp/libxtst6-upgrade.deb "$LIBXTST_DEB_URL"; then
    echo -e "${C_RED}[FAIL] Gagal mengunduh ${LIBXTST_DEB_URL}.${C_NC}"
    rm -f /tmp/libxtst6-upgrade.deb
    exit 1
  fi
  sudo dpkg -i /tmp/libxtst6-upgrade.deb
  rm -f /tmp/libxtst6-upgrade.deb
  echo -e "${C_YELLOW}[INFO] libxtst6 terpasang: $(dpkg-query -W -f='${Version}' libxtst6).${C_NC}"
  echo -e "${C_YELLOW}[INFO] Coba pasang chrome-remote-desktop lagi...${C_NC}"
  if ! install_crd; then
    echo -e "${C_YELLOW}[WARN] Masih gagal (kemungkinan Recommends pipewire tak terpenuhi di noble). Coba tanpa Recommends...${C_NC}"
    install_crd norecommends
  fi
fi

# Fail-fast final: launcher utama + start-host wajib ada. Sejak CRD 159
# binary ada di /opt/google/chrome-remote-desktop/ (bukan /usr/bin/...),
# dan skrip authorize memanggil start-host dari path tersebut.
CRD_DIR=/opt/google/chrome-remote-desktop
CRD_BIN="$CRD_DIR/chrome-remote-desktop"
CRD_START_HOST="$CRD_DIR/start-host"
for required in "$CRD_BIN" "$CRD_START_HOST"; do
  if [ ! -x "$required" ]; then
    echo -e "${C_RED}[FAIL] $required tidak ada/tidak executable setelah install.${C_NC}"
    exit 1
  fi
done

CRD_VERSION="$(dpkg-query -W -f='${Version}' chrome-remote-desktop 2>/dev/null || echo '?')"
echo -e "${C_GREEN}[OK] Chrome Remote Desktop installed: ${CRD_VERSION} (binary: ${CRD_BIN}).${C_NC}"
