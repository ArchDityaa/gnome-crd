#!/usr/bin/env bash
# Wrapper varian GNOME 26 Wayland. Logika bersama ada di
# scripts/lib/authorize-register.sh agar tidak ada salinan yang drift.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

export CRD_WEB_STEP="10/11"
export CRD_WEB_TITLE="Authorize & register Chrome Remote Desktop"
export CRD_WEB_DESKTOP="GNOME"
export CRD_WEB_DEVICE="gnome"
export CRD_WEB_REQUIRE_WAYLAND="1"

exec bash "$SCRIPT_DIR/../lib/authorize-register.sh"
