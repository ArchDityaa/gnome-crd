#!/usr/bin/env bash
# Helper bersama backup/restore state OpenCode untuk workflow Cinnamon.
# Di-source oleh:
#   - scripts/cinnamon/07-restore-opencode-state.sh
#   - scripts/cinnamon/21-sync-opencode-state.sh
#
# Format arsip: tar.gz berisi `home/` (state OpenCode + 9router), `meta/`
# (manifest), dan `repo-wip/` (perubahan repo yang belum di-commit).
# Enkripsi: OpenSSL AES-256-CBC + PBKDF2 200.000 iterasi (passphrase dari
# secret SESSION_STATE_PASSPHRASE).

OPENCODE_STATE_DEFAULT_REPO="ArchDityaa/gnome-crd-session-backup"
OPENCODE_STATE_BRANCH="${OPENCODE_STATE_BRANCH:-state}"
OPENCODE_STATE_SCHEMA=1
OPENCODE_STATE_ITER=200000
OPENCODE_STATE_ENC_FILE="opencode-state-latest.tar.gz.enc"
OPENCODE_STATE_SHA_FILE="opencode-state-latest.tar.gz.enc.sha256"
OPENCODE_STATE_PREV_ENC_FILE="opencode-state-previous.tar.gz.enc"
OPENCODE_STATE_PREV_SHA_FILE="opencode-state-previous.tar.gz.enc.sha256"
OPENCODE_STATE_API_BASE="${OPENCODE_STATE_API_BASE:-https://api.github.com}"

state_info() { echo "[INFO] $*"; }
state_ok() { echo "[OK] $*"; }
state_warn() { echo "[WARN] $*"; }
state_err() { echo "[ERROR] $*" >&2; }

state_repo_slug() {
  local repo="${OPENCODE_STATE_REPO:-$OPENCODE_STATE_DEFAULT_REPO}"
  if [[ ! "$repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
    state_err "OPENCODE_STATE_REPO tidak valid: $repo"
    return 1
  fi
  printf '%s\n' "$repo"
}

state_require_cmds() {
  local cmd
  for cmd in "$@"; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      state_err "Perintah wajib tidak ditemukan: $cmd"
      return 1
    fi
  done
}

state_sha256_file() {
  sha256sum "$1" | awk '{print $1}'
}

state_make_sha256() {
  local file="$1" name="$2" out="$3"
  printf '%s  %s\n' "$(state_sha256_file "$file")" "$name" > "$out"
}

state_read_sha_file() {
  local file="$1" hash
  hash="$(awk 'NR==1 {print $1}' "$file" 2>/dev/null || true)"
  if [[ ! "$hash" =~ ^[0-9a-fA-F]{64}$ ]]; then
    return 1
  fi
  printf '%s\n' "$hash"
}

# Backup SQLite online (aman walau DB sedang dibuka aplikasi).
# Retry singkat untuk mengantisipasi lock/init sementara saat aplikasi baru start.
state_sqlite_backup() {
  local src="$1" dst="$2" attempt
  [ -f "$src" ] || return 0
  mkdir -p "$(dirname -- "$dst")"
  for attempt in 1 2 3; do
    if python3 - "$src" "$dst" <<'PY'
import sqlite3
import sys

src_path, dst_path = sys.argv[1], sys.argv[2]
src = sqlite3.connect(src_path, timeout=10)
dst = sqlite3.connect(dst_path)
try:
    src.backup(dst)
    check = dst.execute("PRAGMA integrity_check").fetchone()
    if not check or check[0] != "ok":
        raise SystemExit(f"integrity_check gagal: {check}")
finally:
    dst.close()
    src.close()
PY
    then
      return 0
    fi
    rm -f "$dst" "$dst-wal" "$dst-shm" "$dst-journal"
    if [ "$attempt" -lt 3 ]; then
      sleep 2
    fi
  done
  return 1
}

state_encrypt_file() {
  local in="$1" out="$2" pass="$3"
  SESSION_STATE_PASSPHRASE="$pass" openssl enc \
    -aes-256-cbc -salt -pbkdf2 -iter "$OPENCODE_STATE_ITER" \
    -in "$in" -out "$out" -pass env:SESSION_STATE_PASSPHRASE
}

state_decrypt_file() {
  local in="$1" out="$2" pass="$3"
  SESSION_STATE_PASSPHRASE="$pass" openssl enc -d \
    -aes-256-cbc -pbkdf2 -iter "$OPENCODE_STATE_ITER" \
    -in "$in" -out "$out" -pass env:SESSION_STATE_PASSPHRASE
}

state_archive_is_safe() {
  local archive="$1"
  tar -tzf "$archive" >/dev/null 2>&1 || return 1
  if tar -tzf "$archive" | grep -Eq '(^/|(^|/)\.\.(/|$))'; then
    return 1
  fi
  return 0
}

# Unduh file dari branch repo private via GitHub Contents API.
# Mencetak HTTP status code ke stdout; isi file ditulis ke $out.
state_download_api_file() {
  local repo="$1" path="$2" ref="$3" out="$4" token="$5" code
  code="$(curl -sS -L --connect-timeout 10 --max-time 60 \
    -o "$out" -w '%{http_code}' \
    -H "Authorization: Bearer $token" \
    -H "Accept: application/vnd.github.raw+json" \
    -H "X-GitHub-Api-Version: 2022-11-28" \
    "$OPENCODE_STATE_API_BASE/repos/$repo/contents/$path?ref=$ref")" || return 1
  printf '%s\n' "$code"
}
