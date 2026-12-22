#!/usr/bin/env bash

crd_tunnel_init() {
  CRD_TUNNEL_ATTEMPTS=0
  CRD_TUNNEL_PIDS=()
  CRD_TUNNEL_URLS=()
  CRD_TUNNEL_HEALTHY=()
  CRD_TUNNEL_LOGS=()
}

crd_tunnel_start() {
  local proto="${1:-}"
  local log_file pid url registered=false healthy=false
  local connect_deadline health_deadline=""
  local start_timeout="${CRD_TUNNEL_START_TIMEOUT:-45}"
  local health_grace="${CRD_TUNNEL_HEALTH_GRACE:-12}"

  CRD_TUNNEL_ATTEMPTS=$((CRD_TUNNEL_ATTEMPTS + 1))
  log_file="$STATE_DIR/tunnel-${CRD_TUNNEL_ATTEMPTS}.log"
  CRD_TUNNEL_LOGS+=("$log_file")
  : > "$log_file"

  if [ -n "$proto" ]; then
    nohup "$CLOUDFLARED" tunnel --no-autoupdate --protocol "$proto" \
      --url "http://127.0.0.1:$PORT" >> "$log_file" 2>&1 &
  else
    nohup "$CLOUDFLARED" tunnel --no-autoupdate \
      --url "http://127.0.0.1:$PORT" >> "$log_file" 2>&1 &
  fi
  pid=$!
  connect_deadline=$((SECONDS + start_timeout))
  url=""

  while [ "$SECONDS" -lt "$connect_deadline" ]; do
    url="$(grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' "$log_file" | head -n1 || true)"
    if grep -q 'Registered tunnel connection' "$log_file"; then
      registered=true
      if [ -z "$health_deadline" ]; then
        health_deadline=$((SECONDS + health_grace))
      fi
    fi

    if [ -n "$url" ] && curl --silent --fail --output /dev/null \
      --connect-timeout 2 --max-time 3 "${url}/${TOKEN}/health"; then
      healthy=true
      registered=true
      break
    fi

    if [ "$registered" = true ] && [ "$SECONDS" -ge "$health_deadline" ]; then
      break
    fi
    kill -0 "$pid" 2>/dev/null || break
    sleep 1
  done

  if [ -n "$url" ] && [ "$registered" = true ] && kill -0 "$pid" 2>/dev/null; then
    CRD_TUNNEL_PIDS+=("$pid")
    CRD_TUNNEL_URLS+=("$url")
    CRD_TUNNEL_HEALTHY+=("$healthy")
    if [ "$healthy" != true ]; then
      echo "::warning::Tunnel terdaftar di Cloudflare, tetapi pemeriksaan HTTPS publik belum berhasil. URL tetap ditampilkan untuk dicoba."
    fi
    return 0
  fi

  crd_tunnel_stop_process "$pid"
  echo "::warning::Cloudflare tidak mengonfirmasi koneksi tunnel${url:+ untuk $url}."
  return 1
}

crd_tunnel_stop_process() {
  local pid="$1"
  local i
  [ -z "$pid" ] && return 0
  kill "$pid" 2>/dev/null || true
  for i in {1..10}; do
    if ! kill -0 "$pid" 2>/dev/null; then
      wait "$pid" 2>/dev/null || true
      return 0
    fi
    sleep 0.1
  done
  kill -9 "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
}

crd_tunnel_cleanup() {
  local pid
  for pid in "${CRD_TUNNEL_PIDS[@]}"; do
    crd_tunnel_stop_process "$pid"
  done
}

crd_tunnel_prune_dead() {
  local index
  for index in "${!CRD_TUNNEL_PIDS[@]}"; do
    if ! kill -0 "${CRD_TUNNEL_PIDS[$index]}" 2>/dev/null; then
      unset 'CRD_TUNNEL_PIDS[index]' 'CRD_TUNNEL_URLS[index]' 'CRD_TUNNEL_HEALTHY[index]'
    fi
  done
}

crd_tunnel_any_alive() {
  crd_tunnel_prune_dead
  local pid
  for pid in "${CRD_TUNNEL_PIDS[@]}"; do
    if kill -0 "$pid" 2>/dev/null; then
      return 0
    fi
  done
  return 1
}

crd_tunnel_print_logs() {
  local log_file
  for log_file in "${CRD_TUNNEL_LOGS[@]}"; do
    echo "--- $log_file ---"
    tail -n 40 "$log_file" || true
  done
}
