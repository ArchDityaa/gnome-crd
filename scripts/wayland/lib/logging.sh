# shellcheck shell=bash
# Kompatibilitas: helper log kini tinggal di scripts/lib/logging.sh agar
# dipakai bersama oleh varian GNOME, Cinnamon, dan Wayland.
# shellcheck source=../../lib/logging.sh
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/../../lib/logging.sh"
