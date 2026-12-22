#!/usr/bin/env bash
# Extracted 1:1 from .github/workflows/cinnamon.yml -- step: Ensure Clean Desktop (no app shortcuts)
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

C_CYAN='\033[1;36m'; C_GREEN='\033[1;32m'; C_YELLOW='\033[1;33m'; C_RED='\033[1;31m'; C_NC='\033[0m'

echo ""
echo "------------------------------------------------------------"
echo -e "${C_CYAN}[STEP 13/19] ENSURE CLEAN DESKTOP (NO APP SHORTCUTS)${C_NC}"
echo "------------------------------------------------------------"

echo -e "${C_YELLOW}[INFO] Membersihkan Desktop Cinnamon (tanpa shortcut aplikasi)...${C_NC}"
sudo mkdir -p /home/runner/Desktop
# Buang sisa shortcut/file di Desktop agar benar-benar kosong dan bersih.
sudo find /home/runner/Desktop -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
sudo chown -R runner:runner /home/runner/Desktop

# Sembunyikan ikon bawaan Nemo (Home/Computer/Trash/Network/Volume) agar
# Desktop benar-benar bersih tanpa ikon aplikasi maupun ikon sistem.
set_gs() { sudo -u runner dbus-run-session -- gsettings set "$@" || true; }
set_gs org.nemo.desktop home-icon-visible false
set_gs org.nemo.desktop computer-icon-visible false
set_gs org.nemo.desktop trash-icon-visible false
set_gs org.nemo.desktop network-icon-visible false
set_gs org.nemo.desktop volumes-visible false
set_gs org.nemo.desktop show-orphaned-desktop-icons false

echo "------------------------------------------------------------"
ls -la /home/runner/Desktop || true
echo "------------------------------------------------------------"
if [ -n "$(ls -A /home/runner/Desktop 2>/dev/null)" ]; then
  echo -e "${C_RED}[FAIL] Desktop masih berisi file/shortcut.${C_NC}"
  exit 1
fi

echo -e "${C_GREEN}[OK] Desktop bersih tanpa shortcut aplikasi.${C_NC}"
