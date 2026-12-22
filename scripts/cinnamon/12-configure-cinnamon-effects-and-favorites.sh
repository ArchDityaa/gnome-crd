#!/usr/bin/env bash
# Extracted 1:1 from .github/workflows/cinnamon.yml -- step: Configure Cinnamon Effects and Favorites
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

C_CYAN='\033[1;36m'; C_GREEN='\033[1;32m'; C_YELLOW='\033[1;33m'; C_NC='\033[0m'

echo ""
echo "------------------------------------------------------------"
echo -e "${C_CYAN}[STEP 11/19] CONFIGURE CINNAMON EFFECTS + FAVORITES${C_NC}"
echo "------------------------------------------------------------"

set_gs() { sudo -u runner dbus-run-session -- gsettings set "$@" || true; }

echo -e "${C_YELLOW}[INFO] Enabling Cinnamon effects (best-effort; software rendering tetap membatasi animasi)...${C_NC}"
set_gs org.cinnamon.desktop.interface enable-animations true
set_gs org.cinnamon desktop-effects true
set_gs org.cinnamon desktop-effects-workspace true
set_gs org.cinnamon desktop-effects-on-menus true
set_gs org.cinnamon desktop-effects-on-dialogs true
set_gs org.cinnamon desktop-effects-change-size true
set_gs org.cinnamon.desktop.interface clock-use-24h true

echo -e "${C_YELLOW}[INFO] Setting animation slowdown 2x (CINNAMON_SLOWDOWN_FACTOR=2)...${C_NC}"
# Cinnamon 6.4 membaca env ini di environment.js dan menyetel
# St.Settings.slow_down_factor: semua easing actor St dan timeline Tweener
# (jendela, menu, workspace, overview) berjalan 2x lebih lambat.
sudo mkdir -p /etc/environment.d
printf 'CINNAMON_SLOWDOWN_FACTOR=2\n' | sudo tee /etc/environment.d/99-cinnamon-animation-slow.conf > /dev/null
# Fallback untuk login via PAM (CRD/display manager) agar env ikut tersedia.
if ! grep -q '^CINNAMON_SLOWDOWN_FACTOR=' /etc/environment 2>/dev/null; then
  printf '\nCINNAMON_SLOWDOWN_FACTOR=2\n' | sudo tee -a /etc/environment > /dev/null
fi
# environment.d per-user (systemd user manager / sesi desktop modern).
sudo -u runner mkdir -p /home/runner/.config/environment.d
printf 'CINNAMON_SLOWDOWN_FACTOR=2\n' \
  | sudo -u runner tee /home/runner/.config/environment.d/99-cinnamon-animation-slow.conf > /dev/null
# Wrapper PATH: cinnamon-launcher menjalankan `cinnamon` lewat PATH, sehingga
# restart Cinnamon (--replace) tetap membawa CINNAMON_SLOWDOWN_FACTOR=2.
sudo install -D -m 0755 "$REPO_ROOT/scripts/cinnamon/cinnamon-wrapper.sh" /usr/local/bin/cinnamon

echo -e "${C_YELLOW}[INFO] Setting favorite apps ke aplikasi yang benar-benar terpasang...${C_NC}"
FAVORITES="['google-chrome.desktop', 'code.desktop', 'org.gnome.Terminal.desktop', 'nemo.desktop'"
if [ -f /usr/share/applications/cinnamon-settings.desktop ]; then
  FAVORITES="$FAVORITES, 'cinnamon-settings.desktop'"
fi
FAVORITES="$FAVORITES]"
set_gs org.cinnamon favorite-apps "$FAVORITES"

sudo chown -R runner:runner /home/runner/.config || true

echo "------------------------------------------------------------"
sudo -u runner dbus-run-session -- gsettings get org.cinnamon favorite-apps || true
sudo -u runner dbus-run-session -- gsettings get org.cinnamon desktop-effects || true
sudo -u runner dbus-run-session -- gsettings get org.cinnamon.desktop.interface enable-animations || true
echo "--- animation slow-down env (system) ---"
sudo cat /etc/environment.d/99-cinnamon-animation-slow.conf 2>/dev/null || true
echo "--- animation slow-down env (user) ---"
sudo -u runner cat /home/runner/.config/environment.d/99-cinnamon-animation-slow.conf 2>/dev/null || true
echo "--- cinnamon wrapper ---"
ls -l /usr/local/bin/cinnamon || true
echo "------------------------------------------------------------"

echo -e "${C_GREEN}[OK] Cinnamon effects/favorites configured; animation slow-down 2x active via CINNAMON_SLOWDOWN_FACTOR=2.${C_NC}"
