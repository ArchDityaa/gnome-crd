#!/usr/bin/env bash

CRD_TUNNEL_LIB_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CRD_TUNNEL_MANAGER="${CRD_TUNNEL_MANAGER:-$CRD_TUNNEL_LIB_DIR/tunnel-manager.py}"

crd_tunnel_init() {
  CRD_TUNNEL_PROVIDER_CONFIG="${CRD_TUNNEL_PROVIDER_CONFIG:-${CRD_TUNNEL_PROVIDERS:-}}"
  export CRD_TUNNEL_PROVIDER_CONFIG
  CRD_TUNNEL_ATTEMPTS=0
  CRD_TUNNEL_PIDS=()
  CRD_TUNNEL_URLS=()
  CRD_TUNNEL_PROVIDERS=()
  CRD_TUNNEL_ROLES=()
  CRD_TUNNEL_LATENCY=()
  CRD_TUNNEL_HEALTHY=()
  CRD_TUNNEL_LOGS=()
  CRD_TUNNEL_MANAGER_PID=""
  CRD_TUNNEL_SIGNATURE=""
  CRD_TUNNEL_PRIMARY=""
}

crd_tunnel_manager_alive() {
  local pidfile="${STATE_DIR:-}/tunnel-manager.pid"
  local pid=""
  [ -n "${STATE_DIR:-}" ] && [ -f "$pidfile" ] || return 1
  pid="$(cat "$pidfile" 2>/dev/null || true)"
  case "$pid" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$pid" 2>/dev/null
}

crd_tunnel_start_manager() {
  local log_file pid_file waited=0
  mkdir -p "$STATE_DIR/tunnel-logs"
  rm -f "$STATE_DIR/tunnel-manager.pid" "$STATE_DIR/tunnel-state.json" \
    "$STATE_DIR/tunnel-signature" "$STATE_DIR/primary-url" "$STATE_DIR/tunnel-pids.json"
  log_file="$STATE_DIR/tunnel-manager.log"
  pid_file="$STATE_DIR/tunnel-manager.pid"
  CRD_TUNNEL_LOGS+=("$log_file")
  nohup python3 "$CRD_TUNNEL_MANAGER" run \
    --state-dir "$STATE_DIR" \
    --port "${PORT:-8787}" \
    --cloudflared "${CLOUDFLARED:-/tmp/cloudflared}" \
    >> "$log_file" 2>&1 &
  CRD_TUNNEL_MANAGER_PID=$!
  while [ "$waited" -lt 50 ]; do
    if [ -s "$pid_file" ]; then
      return 0
    fi
    if ! kill -0 "$CRD_TUNNEL_MANAGER_PID" 2>/dev/null; then
      return 1
    fi
    sleep 0.1
    waited=$((waited + 1))
  done
  kill -0 "$CRD_TUNNEL_MANAGER_PID" 2>/dev/null
}

crd_tunnel_load() {
  local name url role latency
  CRD_TUNNEL_URLS=()
  CRD_TUNNEL_PROVIDERS=()
  CRD_TUNNEL_ROLES=()
  CRD_TUNNEL_LATENCY=()
  CRD_TUNNEL_HEALTHY=()
  while IFS=$'\t' read -r name url role latency; do
    [ -n "$url" ] || continue
    CRD_TUNNEL_PROVIDERS+=("$name")
    CRD_TUNNEL_URLS+=("$url")
    CRD_TUNNEL_ROLES+=("$role")
    CRD_TUNNEL_LATENCY+=("$latency")
    CRD_TUNNEL_HEALTHY+=(true)
  done < <(python3 "$CRD_TUNNEL_MANAGER" urls --state-dir "$STATE_DIR" 2>/dev/null || true)
  [ "${#CRD_TUNNEL_URLS[@]}" -gt 0 ] || return 1
  CRD_TUNNEL_PRIMARY="$(cat "$STATE_DIR/primary-url" 2>/dev/null || true)"
  CRD_TUNNEL_SIGNATURE="$(cat "$STATE_DIR/tunnel-signature" 2>/dev/null || true)"
  return 0
}

# Pastikan tunnel publik sudah hidup DAN lolos verifikasi publik (DNS, TLS,
# konten health ber-nonce). Semua dikelola tunnel-manager.py secara paralel.
crd_tunnel_ensure_public() {
  local hard_deadline="${1:-}"
  local now timeout diff rc=0
  if ! crd_tunnel_manager_alive; then
    if ! crd_tunnel_start_manager; then
      echo "::warning::Tunnel manager gagal dijalankan."
      return 1
    fi
  fi
  now="$(date +%s)"
  timeout="${CRD_TUNNEL_PUBLIC_TIMEOUT:-900}"
  if [ -n "$hard_deadline" ] && [ "$hard_deadline" -gt "$now" ]; then
    diff=$((hard_deadline - now))
    if [ "$diff" -lt "$timeout" ]; then
      timeout="$diff"
    fi
  fi
  python3 "$CRD_TUNNEL_MANAGER" wait-ready --state-dir "$STATE_DIR" --timeout "$timeout" || rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "::warning::Tunnel publik belum lolos verifikasi sampai batas waktu; URL belum diumumkan."
    return 1
  fi
  crd_tunnel_load
}

crd_tunnel_prune_dead() {
  crd_tunnel_load >/dev/null 2>&1 || true
}

crd_tunnel_any_alive() {
  crd_tunnel_manager_alive
}

crd_tunnel_primary_url() {
  cat "$STATE_DIR/primary-url" 2>/dev/null || true
}

crd_tunnel_signature() {
  cat "$STATE_DIR/tunnel-signature" 2>/dev/null || true
}

crd_tunnel_cleanup() {
  local pid="${CRD_TUNNEL_MANAGER_PID:-}"
  if [ -n "${STATE_DIR:-}" ] && [ -f "$CRD_TUNNEL_MANAGER" ]; then
    python3 "$CRD_TUNNEL_MANAGER" stop --state-dir "$STATE_DIR" >/dev/null 2>&1 || true
  fi
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    kill "$pid" 2>/dev/null || true
    sleep 0.2
    kill -9 "$pid" 2>/dev/null || true
  fi
}

crd_tunnel_print_logs() {
  local log_file
  if [ -f "$STATE_DIR/tunnel-manager.log" ]; then
    echo "--- $STATE_DIR/tunnel-manager.log ---"
    tail -n 60 "$STATE_DIR/tunnel-manager.log" || true
  fi
  for log_file in "$STATE_DIR"/tunnel-logs/*.log; do
    [ -f "$log_file" ] || continue
    echo "--- $log_file ---"
    tail -n 25 "$log_file" || true
  done
}
