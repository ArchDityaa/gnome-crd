#!/usr/bin/env bash

CRD_TUNNEL_LIB_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

crd_tunnel_init() {
  CRD_TUNNEL_ATTEMPTS=0
  CRD_TUNNEL_PIDS=()
  CRD_TUNNEL_URLS=()
  CRD_TUNNEL_HEALTHY=()
  CRD_TUNNEL_LOGS=()
}

crd_tunnel_start() {
  local proto="${1:-}"
  local log_file pid url registered=false
  local connect_deadline
  local start_timeout="${CRD_TUNNEL_START_TIMEOUT:-45}"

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
    if [ -n "$url" ] && grep -q 'Registered tunnel connection' "$log_file"; then
      registered=true
      break
    fi
    kill -0 "$pid" 2>/dev/null || break
    sleep 1
  done

  if [ -n "$url" ] && [ "$registered" = true ] && kill -0 "$pid" 2>/dev/null; then
    CRD_TUNNEL_PIDS+=("$pid")
    CRD_TUNNEL_URLS+=("$url")
    CRD_TUNNEL_HEALTHY+=(false)
    return 0
  fi

  crd_tunnel_stop_process "$pid"
  echo "::warning::Cloudflare tidak mengonfirmasi koneksi tunnel${url:+ untuk $url}."
  return 1
}

crd_tunnel_start_lhr() {
  local log_file pid url deadline
  local start_timeout="${CRD_TUNNEL_LHR_TIMEOUT:-25}"

  if ! command -v ssh >/dev/null 2>&1; then
    return 1
  fi
  CRD_TUNNEL_ATTEMPTS=$((CRD_TUNNEL_ATTEMPTS + 1))
  log_file="$STATE_DIR/tunnel-lhr-${CRD_TUNNEL_ATTEMPTS}.log"
  CRD_TUNNEL_LOGS+=("$log_file")
  : > "$log_file"

  nohup ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    -o BatchMode=yes -o ConnectTimeout=10 -o ExitOnForwardFailure=yes \
    -o ServerAliveInterval=15 -o ServerAliveCountMax=3 \
    -R "80:localhost:$PORT" nokey@localhost.run >> "$log_file" 2>&1 &
  pid=$!
  deadline=$((SECONDS + start_timeout))
  url=""

  while [ "$SECONDS" -lt "$deadline" ]; do
    url="$(grep -oE 'https://[a-z0-9.-]+\.lhr\.life' "$log_file" | head -n1 || true)"
    if [ -n "$url" ]; then
      break
    fi
    kill -0 "$pid" 2>/dev/null || break
    sleep 1
  done

  if [ -n "$url" ] && kill -0 "$pid" 2>/dev/null; then
    CRD_TUNNEL_PIDS+=("$pid")
    CRD_TUNNEL_URLS+=("$url")
    CRD_TUNNEL_HEALTHY+=(false)
    return 0
  fi

  crd_tunnel_stop_process "$pid"
  echo "::warning::Tunnel localhost.run gagal dibuat; beralih ke Cloudflare quick tunnel."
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

# Probe DNS otoritatif Cloudflare lalu HTTPS lewat --resolve (tanpa resolver
# sistem, supaya NXDOMAIN dini tidak masuk cache resolver runner).
crd_tunnel_probe() {
  local url="$1"
  local host ip code
  local probe_script="${CRD_TUNNEL_PROBE_SCRIPT:-$CRD_TUNNEL_LIB_DIR/dns-probe.py}"
  host="${url#https://}"

  if [ "${host%.lhr.life}" != "$host" ]; then
    code="$(curl --silent --output /dev/null --write-out '%{http_code}' \
      --connect-timeout 5 --max-time 15 "${url}/${TOKEN}/health" 2>/dev/null || true)"
    if [ "$code" != "200" ]; then
      return 1
    fi
    printf '%s' "localhost.run"
    return 0
  fi

  ip="$(python3 "$probe_script" "$host" 2>/dev/null || true)"
  if [ -z "$ip" ]; then
    return 1
  fi
  code="$(curl --silent --output /dev/null --write-out '%{http_code}' \
    --connect-timeout 3 --max-time 5 \
    --resolve "${host}:443:${ip}" "${url}/${TOKEN}/health" 2>/dev/null || true)"
  if [ "$code" != "200" ]; then
    return 1
  fi
  printf '%s' "$ip"
}

# Tunggu tunnel aktif sampai DNS publik + HTTPS-nya siap.
# Return 0 = siap, 1 = batas waktu habis, 2 = tidak ada proses tunnel hidup.
crd_tunnel_wait_ready() {
  local hard_deadline="${1:-}"
  local max_wait="${CRD_TUNNEL_DNS_TIMEOUT:-900}"
  local interval="${CRD_TUNNEL_DNS_INTERVAL:-3}"
  local now deadline start next_status index ip ready
  now="$(date +%s)"
  deadline=$((now + max_wait))
  if [ -n "$hard_deadline" ] && [ "$hard_deadline" -lt "$deadline" ]; then
    deadline="$hard_deadline"
  fi
  start="$now"
  next_status=$((now + 15))

  while :; do
    crd_tunnel_prune_dead
    if [ "${#CRD_TUNNEL_PIDS[@]}" -eq 0 ]; then
      return 2
    fi
    ready=false
    for index in "${!CRD_TUNNEL_PIDS[@]}"; do
      if [ "${CRD_TUNNEL_HEALTHY[$index]}" = true ]; then
        ready=true
        break
      fi
      if ip="$(crd_tunnel_probe "${CRD_TUNNEL_URLS[$index]}")"; then
        CRD_TUNNEL_HEALTHY[index]=true
        echo "  [INFO] Tunnel siap diakses publik: ${CRD_TUNNEL_URLS[$index]} ($ip, $(( $(date +%s) - start ))s)"
        ready=true
        break
      fi
    done
    if [ "$ready" = true ]; then
      return 0
    fi
    now="$(date +%s)"
    if [ "$now" -ge "$deadline" ]; then
      return 1
    fi
    if [ "$now" -ge "$next_status" ]; then
      echo "  [INFO] Menunggu DNS publik Cloudflare (propagasi quick tunnel)... $((now - start))s"
      next_status=$((now + 15))
    fi
    sleep "$interval"
  done
}

# Pastikan ada minimal satu tunnel hidup dan sudah bisa diakses publik.
crd_tunnel_ensure_public() {
  local hard_deadline="${1:-}"
  local attempt rc now lhr_timeout

  lhr_timeout="${CRD_TUNNEL_LHR_READY_TIMEOUT:-45}"
  for attempt in 1 2; do
    if ! crd_tunnel_any_alive; then
      if crd_tunnel_start_lhr; then
        echo "  [INFO] Menunggu tunnel bisa diakses publik (localhost.run)..."
        now="$(date +%s)"
        rc=0
        crd_tunnel_wait_ready "$((now + lhr_timeout))" || rc=$?
        if [ "$rc" -eq 0 ]; then
          return 0
        fi
        echo "::warning::Tunnel localhost.run belum menjawab; beralih ke Cloudflare quick tunnel."
        crd_tunnel_cleanup
        crd_tunnel_prune_dead
      fi
      if ! crd_tunnel_start; then
        echo "::warning::Tunnel QUIC gagal, mencoba protocol http2..."
        if ! crd_tunnel_start http2; then
          echo "::warning::Tunnel http2 alternatif gagal dibuat."
          return 1
        fi
      fi
      echo "  [INFO] Menunggu tunnel bisa diakses publik (DNS Cloudflare)..."
    fi
    rc=0
    crd_tunnel_wait_ready "$hard_deadline" || rc=$?
    if [ "$rc" -eq 0 ]; then
      return 0
    fi
    if [ "$rc" -eq 1 ]; then
      echo "::warning::DNS publik tunnel belum menyebar sampai batas waktu; URL tetap ditampilkan dengan peringatan."
      return 0
    fi
    echo "::warning::Tunnel berhenti sebelum siap; mencoba start ulang (${attempt}/2)..."
    crd_tunnel_cleanup
    crd_tunnel_prune_dead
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
