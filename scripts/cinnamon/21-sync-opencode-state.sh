#!/usr/bin/env bash
# Sync state OpenCode (sesi, config, credential), ~/.9router, dan WIP repo
# ke repo GitHub privat dalam arsip terenkripsi (branch `state`).
#
# Mode:
#   --once              (default) satu kali sync
#   --final             satu kali sync checkpoint akhir
#   --loop              sync periodik untuk background keep-alive
#   --interval <detik>  interval sukses mode loop (default: OPENCODE_SYNC_INTERVAL atau 300)
#
# Secret/variable:
#   SESSION_BACKUP_TOKEN        (secret) token repo backup privat
#   SESSION_STATE_PASSPHRASE    (secret) passphrase enkripsi OpenSSL
#   OPENCODE_STATE_REPO         (opsional) default ArchDityaa/gnome-crd-session-backup
#   OPENCODE_SYNC_INITIAL_DELAY (opsional, mode loop) jeda sebelum sync pertama, default 60
#   OPENCODE_SYNC_RETRY_DELAY   (opsional, mode loop) jeda retry setelah gagal, default 30
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=../lib/opencode-state.sh
source "$SCRIPT_DIR/../lib/opencode-state.sh"

C_CYAN='\033[1;36m'; C_GREEN='\033[1;32m'; C_YELLOW='\033[1;33m'; C_NC='\033[0m'

MODE="once"
INTERVAL="${OPENCODE_SYNC_INTERVAL:-300}"
INITIAL_DELAY="${OPENCODE_SYNC_INITIAL_DELAY:-60}"
RETRY_DELAY="${OPENCODE_SYNC_RETRY_DELAY:-30}"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --once) MODE="once"; shift ;;
    --final) MODE="final"; shift ;;
    --loop) MODE="loop"; shift ;;
    --interval)
      [ "$#" -ge 2 ] || { state_err "--interval butuh nilai detik."; exit 2; }
      INTERVAL="$2"; shift 2 ;;
    -h|--help)
      sed -n '2,16p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0 ;;
    *)
      state_err "Argumen tidak dikenal: $1"
      exit 2 ;;
  esac
done

if [[ ! "$INTERVAL" =~ ^[0-9]+$ ]] || [ "$INTERVAL" -lt 1 ]; then
  state_err "Interval tidak valid: $INTERVAL"
  exit 2
fi
if [[ ! "$INITIAL_DELAY" =~ ^[0-9]+$ ]]; then
  state_err "Initial delay tidak valid: $INITIAL_DELAY"
  exit 2
fi
if [[ ! "$RETRY_DELAY" =~ ^[0-9]+$ ]] || [ "$RETRY_DELAY" -lt 1 ]; then
  state_err "Retry delay tidak valid: $RETRY_DELAY"
  exit 2
fi

TOKEN="${SESSION_BACKUP_TOKEN:-}"
PASSPHRASE="${SESSION_STATE_PASSPHRASE:-}"
if [ -z "$TOKEN" ] || [ -z "$PASSPHRASE" ]; then
  echo "[INFO] Sync state OpenCode dilewati: SESSION_BACKUP_TOKEN / SESSION_STATE_PASSPHRASE belum diset."
  exit 0
fi

REPO="$(state_repo_slug)"
BRANCH="$OPENCODE_STATE_BRANCH"
TARGET_HOME="${OPENCODE_STATE_HOME:-$HOME}"
SOURCE_REPO="${OPENCODE_STATE_REPO_DIR:-$REPO_ROOT}"
LAST_FP_FILE="${OPENCODE_STATE_LAST_FP_FILE:-$TARGET_HOME/.cache/opencode-state-sync/last.sha}"

state_require_cmds curl openssl tar sha256sum git python3 base64 timeout flock

umask 077
WORKROOT="$(mktemp -d "${TMPDIR:-/tmp}/opencode-state-sync.XXXXXX")"
trap 'rm -rf "$WORKROOT"' EXIT

LOCK_FILE="${TMPDIR:-/tmp}/opencode-state-sync.lock"
mkdir -p "$(dirname -- "$LOCK_FILE")"
exec 9>>"$LOCK_FILE"
if ! flock -n 9; then
  echo "[INFO] Sync state OpenCode lain sedang berjalan; dilewati."
  exit 0
fi

snapshot_fingerprint() {
  local stage="$1"
  (
    cd "$stage"
    find home repo-wip -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum
  ) | sha256sum | awk '{print $1}'
}

copy_state_dir() {
  local run="$1" rel="$2"
  if [ -d "$TARGET_HOME/$rel" ]; then
    mkdir -p "$(dirname -- "$run/stage/home/$rel")"
    cp -a "$TARGET_HOME/$rel" "$run/stage/home/$rel"
  fi
}

# Salin state 9router yang perlu dipertahankan (auth, DB, secret), tanpa
# runtime/log/katalog model/backup SQLite yang besar dan bersifat regenerable.
copy_router_state() {
  local run="$1"
  local src="$TARGET_HOME/.9router"
  local dst="$run/stage/home/.9router"
  [ -d "$src" ] || return 0
  mkdir -p "$dst"
  local item base dbitem dbname
  for item in "$src"/* "$src"/.[!.]* "$src"/..?*; do
    [ -e "$item" ] || [ -L "$item" ] || continue
    base="$(basename -- "$item")"
    case "$base" in
      runtime|logs|launcher.pid|model-catalog*.json)
        continue ;;
      db)
        mkdir -p "$dst/db"
        for dbitem in "$item"/* "$item"/.[!.]* "$item"/..?*; do
          [ -e "$dbitem" ] || [ -L "$dbitem" ] || continue
          dbname="$(basename -- "$dbitem")"
          case "$dbname" in
            backups|data.sqlite|data.sqlite-wal|data.sqlite-shm|data.sqlite-journal)
              continue ;;
          esac
          cp -a "$dbitem" "$dst/db/" || return 1
        done
        ;;
      *)
        cp -a "$item" "$dst/" || return 1
        ;;
    esac
  done
}

build_wip() {
  local stage="$1"
  local out="$stage/repo-wip"
  mkdir -p "$out"
  if git -C "$SOURCE_REPO" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git -C "$SOURCE_REPO" status --short > "$out/status.txt" 2>/dev/null || true
    git -C "$SOURCE_REPO" diff --binary HEAD > "$out/changes.patch" 2>/dev/null || true
    local list="$WORKROOT/untracked.list"
    : > "$list"
    git -C "$SOURCE_REPO" ls-files --others --exclude-standard -z > "$list" 2>/dev/null || true
    if [ -s "$list" ]; then
      if ! tar -C "$SOURCE_REPO" --null -T "$list" -czf "$out/untracked.tar.gz"; then
        state_warn "Gagal mengarsipkan file untracked repo; dilewati."
        rm -f "$out/untracked.tar.gz"
      fi
    fi
    cat > "$out/README.txt" <<'EOF'
Perubahan repo yang belum di-commit (dibuat otomatis oleh sync state OpenCode).
- changes.patch : `git diff --binary HEAD` -> terapkan dengan `git apply --binary changes.patch`
- status.txt    : `git status --short` saat snapshot dibuat
- untracked.tar.gz : file untracked non-ignored -> ekstrak di root repo
Tidak diterapkan otomatis saat restore; periksa dulu sebelum apply.
EOF
  else
    printf 'Bukan git repo: %s\n' "$SOURCE_REPO" > "$out/README.txt"
  fi
}

upload_snapshot() {
  local run="$1" hash="$2" snapshot_id="$3"
  local ref_code branch_exists=0
  ref_code="$(curl -sS --connect-timeout 10 --max-time 30 \
    -o "$run/ref.json" -w '%{http_code}' \
    -H "Authorization: Bearer $TOKEN" \
    -H "Accept: application/vnd.github+json" \
    -H "X-GitHub-Api-Version: 2022-11-28" \
    "$OPENCODE_STATE_API_BASE/repos/$REPO/git/ref/heads/$BRANCH")" || {
      state_warn "Gagal memeriksa branch $BRANCH di repo backup."
      return 1
    }
  case "$ref_code" in
    200) branch_exists=1 ;;
    404|409) branch_exists=0 ;;
    *) state_warn "Cek branch $BRANCH gagal (HTTP $ref_code)."; return 1 ;;
  esac

  local remote_enc="$run/remote-latest.enc"
  local remote_sha="$run/remote-latest.sha256"
  local expected=""
  if [ "$branch_exists" -eq 1 ]; then
    local code
    if ! code="$(state_download_api_file "$REPO" "$OPENCODE_STATE_SHA_FILE" "$BRANCH" "$remote_sha" "$TOKEN")"; then
      state_warn "Gagal mengunduh checksum remote."
      return 1
    fi
    if [ "$code" = "200" ]; then
      expected="$(state_read_sha_file "$remote_sha" 2>/dev/null || true)"
      if [ -n "$expected" ] && [ "$expected" = "$hash" ]; then
        state_info "State OpenCode tidak berubah (sha256 ${hash:0:12}...); upload dilewati."
        return 0
      fi
    elif [ "$code" != "404" ]; then
      state_warn "Gagal mengunduh checksum remote (HTTP $code)."
      return 1
    fi

    if ! code="$(state_download_api_file "$REPO" "$OPENCODE_STATE_ENC_FILE" "$BRANCH" "$remote_enc" "$TOKEN")"; then
      state_warn "Gagal mengunduh snapshot latest remote untuk previous."
      return 1
    fi
    if [ "$code" = "200" ]; then
      if [ -n "$expected" ] && [ "$(state_sha256_file "$remote_enc")" != "$expected" ]; then
        state_warn "Snapshot latest remote tidak cocok dengan checksum; upload dibatalkan agar previous tidak rusak."
        return 1
      fi
    elif [ "$code" = "404" ]; then
      rm -f "$remote_enc"
    else
      state_warn "Gagal mengunduh snapshot latest remote (HTTP $code)."
      return 1
    fi
  fi

  local gitdir="$run/push-repo"
  rm -rf "$gitdir"
  mkdir -p "$gitdir"
  git -C "$gitdir" init -q -b "$BRANCH" || return 1
  git -C "$gitdir" config user.name "github-actions[bot]"
  git -C "$gitdir" config user.email "41898282+github-actions[bot]@users.noreply.github.com"
  git -C "$gitdir" config commit.gpgsign false
  cp "$run/snapshot.enc" "$gitdir/$OPENCODE_STATE_ENC_FILE" || return 1
  state_make_sha256 "$gitdir/$OPENCODE_STATE_ENC_FILE" "$OPENCODE_STATE_ENC_FILE" \
    "$gitdir/$OPENCODE_STATE_SHA_FILE"
  if [ -f "$remote_enc" ]; then
    cp "$remote_enc" "$gitdir/$OPENCODE_STATE_PREV_ENC_FILE" || return 1
    state_make_sha256 "$gitdir/$OPENCODE_STATE_PREV_ENC_FILE" "$OPENCODE_STATE_PREV_ENC_FILE" \
      "$gitdir/$OPENCODE_STATE_PREV_SHA_FILE"
  fi

  git -C "$gitdir" add -A || return 1
  git -C "$gitdir" commit -q -m "state: snapshot OpenCode ${snapshot_id}" || return 1

  local auth_b64 git_url
  auth_b64="$(printf 'x-access-token:%s' "$TOKEN" | base64 | tr -d '\n')"
  git_url="${OPENCODE_STATE_GIT_URL:-https://github.com/${REPO}.git}"
  git -C "$gitdir" config --local http.extraheader "AUTHORIZATION: basic $auth_b64" || return 1
  git -C "$gitdir" remote add origin "$git_url" || return 1

  local push_ok=0
  if GIT_TERMINAL_PROMPT=0 timeout 90 git -C "$gitdir" -c credential.helper= \
      push --quiet --force origin "HEAD:refs/heads/${BRANCH}"; then
    push_ok=1
  fi
  git -C "$gitdir" config --local --unset http.extraheader || true
  if [ "$push_ok" -ne 1 ]; then
    state_warn "Push snapshot ke repo backup gagal."
    return 1
  fi
  return 0
}

sync_once() {
  if [ ! -e "$TARGET_HOME/.local/share/opencode/opencode.db" ] \
     && [ ! -d "$TARGET_HOME/.config/opencode" ] \
     && [ ! -d "$TARGET_HOME/.9router" ]; then
    state_info "State OpenCode belum ada di $TARGET_HOME; sync dilewati."
    return 0
  fi

  local run="$WORKROOT/current"
  rm -rf "$run"
  mkdir -p "$run/stage/home" "$run/stage/meta" "$run/stage/repo-wip"

  copy_state_dir "$run" ".local/share/opencode" || return 1
  copy_state_dir "$run" ".config/opencode" || return 1
  copy_state_dir "$run" ".local/state/opencode" || return 1
  copy_router_state "$run" || return 1

  # OpenCode: backup SQLite online, buang WAL/SHM/log/runtime service.
  local oc_share="$run/stage/home/.local/share/opencode"
  if [ -d "$oc_share" ]; then
    rm -rf "$oc_share/log"
    rm -f "$oc_share/opencode.db" "$oc_share/opencode.db-wal" \
      "$oc_share/opencode.db-shm" "$oc_share/opencode.db-journal"
    if ! state_sqlite_backup "$TARGET_HOME/.local/share/opencode/opencode.db" "$oc_share/opencode.db"; then
      state_warn "Backup SQLite opencode.db gagal."
      return 1
    fi
  fi
  rm -f "$run/stage/home/.config/opencode/service.json"
  rm -f "$run/stage/home/.local/state/opencode/service.json"
  rm -rf "$run/stage/home/.local/state/opencode/pty"

  # 9router: backup SQLite online, buang WAL/SHM.
  local router_db="$run/stage/home/.9router/db"
  if [ -d "$router_db" ]; then
    rm -f "$router_db/data.sqlite" "$router_db/data.sqlite-wal" \
      "$router_db/data.sqlite-shm" "$router_db/data.sqlite-journal"
    if ! state_sqlite_backup "$TARGET_HOME/.9router/db/data.sqlite" "$router_db/data.sqlite"; then
      state_warn "Backup SQLite 9router gagal."
      return 1
    fi
  fi

  build_wip "$run/stage"

  local fp
  fp="$(snapshot_fingerprint "$run/stage")"
  if [ "${OPENCODE_STATE_FORCE_UPLOAD:-0}" != "1" ] \
     && [ -f "$LAST_FP_FILE" ] \
     && [ "$(cat "$LAST_FP_FILE" 2>/dev/null || true)" = "$fp" ]; then
    state_info "State OpenCode sama dengan sync terakhir (${fp:0:12}...); sync dilewati."
    return 0
  fi

  local snapshot_id created_at
  snapshot_id="$(date -u +%Y%m%d-%H%M%S)"
  created_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  {
    printf 'SCHEMA=%s\n' "$OPENCODE_STATE_SCHEMA"
    printf 'SNAPSHOT_ID=%s\n' "$snapshot_id"
    printf 'CREATED_AT=%s\n' "$created_at"
    printf 'OPENCODE_VERSION=%s\n' "$(opencode --version 2>/dev/null | head -n1 || true)"
  } > "$run/stage/meta/manifest.txt"

  local bundle="$run/bundle.tar.gz"
  local enc="$run/snapshot.enc"
  local verify="$run/verify.tar.gz"
  if ! tar -C "$run/stage" -czf "$bundle" home meta repo-wip; then
    state_warn "Gagal membuat arsip state."
    return 1
  fi
  if ! state_archive_is_safe "$bundle"; then
    state_warn "Arsip state tidak valid/tidak aman."
    return 1
  fi
  if ! state_encrypt_file "$bundle" "$enc" "$PASSPHRASE"; then
    state_warn "Enkripsi arsip state gagal."
    return 1
  fi
  if ! state_decrypt_file "$enc" "$verify" "$PASSPHRASE" || ! cmp -s "$bundle" "$verify"; then
    state_warn "Verifikasi enkripsi arsip state gagal."
    return 1
  fi
  rm -f "$verify"

  local hash size_kb
  hash="$(state_sha256_file "$enc")"
  size_kb=$(( $(stat -c '%s' "$enc") / 1024 ))
  if ! upload_snapshot "$run" "$hash" "$snapshot_id"; then
    return 1
  fi

  mkdir -p "$(dirname -- "$LAST_FP_FILE")" || return 1
  printf '%s\n' "$fp" > "$LAST_FP_FILE" || return 1
  echo -e "${C_GREEN}[OK] Sync state OpenCode selesai: snapshot ${snapshot_id} (${size_kb} KiB, sha256 ${hash:0:12}...).${C_NC}"
  return 0
}

if [ "$MODE" = "loop" ]; then
  STOP=0
  SLEEP_PID=""
  trap 'STOP=1; if [ -n "${SLEEP_PID:-}" ]; then kill "$SLEEP_PID" 2>/dev/null || true; fi' TERM INT
  echo -e "${C_CYAN}[INFO] Sync state OpenCode loop aktif (interval ${INTERVAL}s, initial delay ${INITIAL_DELAY}s, retry ${RETRY_DELAY}s).${C_NC}"
  if [ "$INITIAL_DELAY" -gt 0 ]; then
    sleep "$INITIAL_DELAY" &
    SLEEP_PID=$!
    wait "$SLEEP_PID" 2>/dev/null || true
    SLEEP_PID=""
  fi
  while [ "$STOP" -eq 0 ]; do
    if sync_once; then
      NEXT_DELAY="$INTERVAL"
    else
      state_warn "Sync state OpenCode gagal; akan dicoba lagi dalam ${RETRY_DELAY}s."
      NEXT_DELAY="$RETRY_DELAY"
    fi
    [ "$STOP" -eq 1 ] && break
    sleep "$NEXT_DELAY" &
    SLEEP_PID=$!
    wait "$SLEEP_PID" 2>/dev/null || true
    SLEEP_PID=""
  done
  exit 0
fi

if [ "$MODE" = "final" ]; then
  echo -e "${C_CYAN}[INFO] Final sync state OpenCode...${C_NC}"
fi

if sync_once; then
  exit 0
else
  exit 1
fi
