#!/usr/bin/env bash
# Extracted 1:1 from .github/workflows/gnome26-wayland-beta.yml -- step: System Performance Tuning
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=lib/logging.sh
source "$SCRIPT_DIR/lib/logging.sh"

step "TUNE" "System performance tuning"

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
# Best-effort: bila paket gagal dipasang (mis. mirror sesaat down), jangan
# menggagalkan seluruh build. apt list sudah segar dari step Prepare System,
# jadi tidak perlu `apt-get update` ganda di sini.
setup_irqbalance() {
  if ! command -v irqbalance > /dev/null 2>&1; then
    sudo apt-get install -y -qq irqbalance
  fi
  sudo systemctl enable --now irqbalance
}

run_quiet "Terapkan tuning sysctl" apply_sysctl
RQ_SOFT=1 run_quiet "Pasang dan aktifkan irqbalance" setup_irqbalance || true

if systemctl is-active --quiet irqbalance 2>/dev/null; then
  ok "Tuning sistem selesai (sysctl diterapkan, irqbalance active)"
else
  warn "sysctl diterapkan; irqbalance tidak aktif (opsional, dilewati)"
fi
step_done
