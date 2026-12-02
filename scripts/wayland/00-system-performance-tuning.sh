#!/usr/bin/env bash
# Extracted 1:1 from .github/workflows/gnome26-wayland-beta.yml -- step: System Performance Tuning
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=lib/logging.sh
source "$SCRIPT_DIR/lib/logging.sh"

step "00/12" "System performance tuning"

# --- sysctl tuning (live, tanpa restart, aman untuk proses CRD) ---
apply_sysctl() {
  sudo sysctl -w vm.swappiness=10
  sudo sysctl -w vm.vfs_cache_pressure=50
  sudo sysctl -w vm.dirty_background_ratio=5
  sudo sysctl -w vm.dirty_ratio=10
  sudo sysctl -w vm.dirty_writeback_centisecs=300
  sudo sysctl -w vm.dirty_expire_centisecs=2000
  sudo sysctl -w vm.watermark_scale_factor=5
  sudo sysctl -w net.core.netdev_max_backlog=2000
}

# --- irqbalance: distribusi interupsi ke semua 4 core CPU ---
setup_irqbalance() {
  if ! command -v irqbalance > /dev/null 2>&1; then
    sudo apt-get update -qq
    sudo apt-get install -y -qq irqbalance
  fi
  sudo systemctl enable --now irqbalance
}

run_quiet "Terapkan tuning sysctl" apply_sysctl
run_quiet "Pasang dan aktifkan irqbalance" setup_irqbalance

ok "Tuning sistem selesai (swappiness=10, vfs_cache_pressure=50, netdev_max_backlog=2000, irqbalance active)"
step_done
