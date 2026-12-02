#!/usr/bin/env bash
# Wrapper varian Cinnamon 26. Logika monitor bersama ada di
# scripts/lib/keep-alive-x11.sh agar GNOME dan Cinnamon tidak drift.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

export KEEPALIVE_SESSION_PROC="cinnamon"
export KEEPALIVE_DESKTOP_LABEL="Cinnamon X11"

exec bash "$SCRIPT_DIR/../lib/keep-alive-x11.sh"
