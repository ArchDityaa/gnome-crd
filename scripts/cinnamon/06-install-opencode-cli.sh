#!/usr/bin/env bash
# Install OpenCode CLI (@opencode/cli) untuk workflow Cinnamon.
# Opsional pin versi lewat repository variable OPENCODE_CLI_VERSION.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

C_CYAN='\033[1;36m'; C_GREEN='\033[1;32m'; C_YELLOW='\033[1;33m'; C_RED='\033[1;31m'; C_NC='\033[0m'

run_root() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  else
    sudo "$@"
  fi
}

echo ""
echo "------------------------------------------------------------"
echo -e "${C_CYAN}[STEP 06/21] INSTALL OPENCODE CLI${C_NC}"
echo "------------------------------------------------------------"

if ! command -v npm >/dev/null 2>&1; then
  echo -e "${C_YELLOW}[INFO] npm tidak ditemukan; memasang nodejs + npm...${C_NC}"
  run_root env DEBIAN_FRONTEND=noninteractive apt-get update -qq
  run_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends nodejs npm
fi

NPM_BIN="$(command -v npm)"
OPENCODE_CLI_VERSION="${OPENCODE_CLI_VERSION:-latest}"
if [ -z "$OPENCODE_CLI_VERSION" ]; then
  OPENCODE_CLI_VERSION="latest"
fi
if [[ ! "$OPENCODE_CLI_VERSION" =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo -e "${C_RED}[FAIL] OPENCODE_CLI_VERSION tidak valid: ${OPENCODE_CLI_VERSION}${C_NC}"
  exit 1
fi

if [ "$OPENCODE_CLI_VERSION" = "latest" ]; then
  PACKAGE="@opencode/cli"
else
  PACKAGE="@opencode/cli@${OPENCODE_CLI_VERSION}"
fi

echo -e "${C_YELLOW}[INFO] npm install -g ${PACKAGE}${C_NC}"
run_root env PATH="$PATH" "$NPM_BIN" install -g --no-audit --no-fund "$PACKAGE"

if ! command -v opencode >/dev/null 2>&1 && [ -x /usr/local/bin/opencode ]; then
  export PATH="/usr/local/bin:$PATH"
fi

if ! command -v opencode >/dev/null 2>&1; then
  echo -e "${C_RED}[FAIL] Binary opencode tidak ditemukan setelah instalasi.${C_NC}"
  exit 1
fi

VERSION="$(opencode --version 2>/dev/null | head -n1 || true)"
echo -e "${C_GREEN}[OK] OpenCode CLI terpasang: $(command -v opencode) (${VERSION:-unknown})${C_NC}"
