#!/usr/bin/env bash
# Wrapper varian Cinnamon 26. Logika bersama ada di
# scripts/lib/authorize-register.sh agar tidak ada salinan yang drift.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

export CRD_WEB_STEP="17/19"
export CRD_WEB_TITLE="Authorize & register Chrome Remote Desktop"
export CRD_WEB_DESKTOP="Cinnamon"
export CRD_WEB_DEVICE="cinnamon"
export CRD_WEB_REQUIRE_WAYLAND="0"

exec bash "$SCRIPT_DIR/../lib/authorize-register.sh"
