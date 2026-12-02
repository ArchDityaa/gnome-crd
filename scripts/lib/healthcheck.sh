# shellcheck shell=bash
# Healthcheck ringan yang bisa dipakai varian X11 maupun Wayland.
# Output JSON satu baris agar mudah di-append ke JSONL / artifact.
#
# Pemakaian:
#   source scripts/lib/healthcheck.sh
#   HC_SESSION_PROC=gnome-shell HC_WAYLAND=1 healthcheck_append
#   healthcheck_warn
#
# HC_LOG bisa diarahkan ke $GITHUB_WORKSPACE/artifacts/health.jsonl agar
# ikut terunggah sebagai artifact.

HC_SESSION_PROC="${HC_SESSION_PROC:-gnome-shell}"
HC_WAYLAND="${HC_WAYLAND:-0}"
HC_DISK_WARN="${HC_DISK_WARN:-90}"
HC_MEM_WARN="${HC_MEM_WARN:-90}"
HC_RUNNER_UID="${HC_RUNNER_UID:-$(id -u runner 2>/dev/null || echo 1000)}"

hc_as_runner() {
  sudo -u runner env \
    XDG_RUNTIME_DIR="/run/user/$HC_RUNNER_UID" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$HC_RUNNER_UID/bus" \
    "$@"
}

hc_bool() {
  if "$@" >/dev/null 2>&1; then printf 'true'; else printf 'false'; fi
}

hc_warn() {
  if declare -F warn >/dev/null; then
    warn "$*"
  else
    printf '  ! %s\n' "$*" >&2
  fi
}

hc_disk_pct() {
  df -P / 2>/dev/null | awk 'NR==2 {gsub("%","",$5); print $5+0}' || true
}

hc_mem_pct() {
  awk '/MemTotal:/{t=$2} /MemAvailable:/{a=$2} END {if (t>0) printf "%d", (t-a)*100/t; else print 0}' \
    /proc/meminfo 2>/dev/null || true
}

hc_crash_count() {
  local dir="/run/user/$HC_RUNNER_UID/crd_crashpad/completed"
  { find "$dir" -maxdepth 1 -name '*.dmp' 2>/dev/null | wc -l | tr -d ' '; } || true
}

hc_wayland_socket() {
  { hc_as_runner systemctl --user show-environment 2>/dev/null \
    | sed -n 's/^WAYLAND_DISPLAY=//p' | head -n1; } || true
}

healthcheck_json() {
  local host shell portal wayland sock disk mem crashes load
  host="$(hc_bool systemctl is-active --quiet chrome-remote-desktop@runner)"
  shell="$(hc_bool pgrep -u runner -x "$HC_SESSION_PROC")"
  portal="$(hc_bool hc_as_runner systemctl --user is-active --quiet xdg-desktop-portal-gnome.service)"
  wayland="false"
  sock=""
  if [ "$HC_WAYLAND" = "1" ]; then
    sock="$(hc_wayland_socket)"
    if [ -n "$sock" ] && [ -S "/run/user/$HC_RUNNER_UID/$sock" ]; then
      wayland="true"
    fi
  fi
  disk="$(hc_disk_pct)"
  mem="$(hc_mem_pct)"
  crashes="$(hc_crash_count)"
  load="$(awk '{print $1}' /proc/loadavg 2>/dev/null || true)"
  printf '{"ts":%s,"host":%s,"session":%s,"portal":%s,"wayland":%s,"wayland_display":"%s","disk_pct":%s,"mem_pct":%s,"crash_dumps":%s,"load1":%s}\n' \
    "$(date +%s)" "$host" "$shell" "$portal" "$wayland" "$sock" \
    "${disk:-0}" "${mem:-0}" "${crashes:-0}" "${load:-0}"
}

healthcheck_append() {
  local log="${HC_LOG:-${CI_LOG_DIR:-/tmp/ci-logs}/health.jsonl}"
  mkdir -p "$(dirname "$log")"
  healthcheck_json >> "$log"
}

healthcheck_warn() {
  local disk mem crashes
  disk="$(hc_disk_pct)"
  mem="$(hc_mem_pct)"
  crashes="$(hc_crash_count)"
  if [ "${disk:-0}" -ge "$HC_DISK_WARN" ]; then
    hc_warn "Disk / terpakai ${disk}% (ambang ${HC_DISK_WARN}%) · bersihkan cache sebelum penuh"
  fi
  if [ "${mem:-0}" -ge "$HC_MEM_WARN" ]; then
    hc_warn "RAM terpakai ${mem}% (ambang ${HC_MEM_WARN}%) · tutup aplikasi berat"
  fi
  if [ "${crashes:-0}" -gt 0 ]; then
    hc_warn "Crash dump CRD terdeteksi: ${crashes} file di /run/user/$HC_RUNNER_UID/crd_crashpad/completed"
  fi
}
