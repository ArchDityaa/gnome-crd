#!/usr/bin/env bash
# Restore state OpenCode (sesi, config, credential terenkripsi) dari repo
# backup privat ke home runner SEBELUM desktop/OpenCode dipakai.
# Bersifat opsional: bila secret belum lengkap atau snapshot belum ada,
# script keluar dengan sukses tanpa mengubah apa pun.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=../lib/opencode-state.sh
source "$SCRIPT_DIR/../lib/opencode-state.sh"

C_CYAN='\033[1;36m'; C_GREEN='\033[1;32m'; C_YELLOW='\033[1;33m'; C_RED='\033[1;31m'; C_NC='\033[0m'

TARGET_HOME="${OPENCODE_STATE_HOME:-$HOME}"
BRANCH="$OPENCODE_STATE_BRANCH"
RESTORED_SNAPSHOT_ID=""
RESTORED_GENERATION=""

echo ""
echo "------------------------------------------------------------"
echo -e "${C_CYAN}[STEP 07/21] RESTORE OPENCODE STATE${C_NC}"
echo "------------------------------------------------------------"

TOKEN="${SESSION_BACKUP_TOKEN:-}"
PASSPHRASE="${SESSION_STATE_PASSPHRASE:-}"
if [ -z "$TOKEN" ] || [ -z "$PASSPHRASE" ]; then
  echo -e "${C_YELLOW}[INFO] Restore state OpenCode dilewati: SESSION_BACKUP_TOKEN / SESSION_STATE_PASSPHRASE belum diset.${C_NC}"
  exit 0
fi

REPO="$(state_repo_slug)"
state_require_cmds curl openssl tar sha256sum

# Jangan menimpa database saat OpenCode masih berjalan. Pengecekan proses
# hanya untuk home produksi; test lokal memakai OPENCODE_STATE_HOME sementara.
if [ "${OPENCODE_STATE_ALLOW_RUNNING:-0}" != "1" ] && [ "$TARGET_HOME" = "/home/runner" ]; then
  if pgrep -u "$(id -u)" -x opencode >/dev/null 2>&1; then
    echo -e "${C_RED}[FAIL] Proses opencode sedang berjalan; hentikan dulu sebelum restore state.${C_NC}"
    exit 1
  fi
fi

umask 077
WORK="$(mktemp -d "${TMPDIR:-/tmp}/opencode-state-restore.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

restore_stage() {
  local stage="$1"
  local manifest="$stage/meta/manifest.txt"
  local snapshot_id=""
  snapshot_id="$(sed -n 's/^SNAPSHOT_ID=//p' "$manifest" 2>/dev/null | head -n1 || true)"
  if [[ ! "$snapshot_id" =~ ^[A-Za-z0-9._-]+$ ]]; then
    snapshot_id="$(date -u +%Y%m%d-%H%M%S)"
  fi

  local rel target
  for rel in ".local/share/opencode" ".config/opencode" ".local/state/opencode" ".9router"; do
    if [ -d "$stage/home/$rel" ]; then
      target="$TARGET_HOME/$rel"
      mkdir -p "$(dirname -- "$target")" || return 1
      rm -rf "$target" || return 1
      cp -a "$stage/home/$rel" "$target" || return 1
    fi
  done

  # File credential/config dibuat ketat (600).
  local f
  for f in \
    "$TARGET_HOME/.config/opencode/opencode.json" \
    "$TARGET_HOME/.config/opencode/auth.json" \
    "$TARGET_HOME/.local/share/opencode/opencode.db"; do
    if [ -f "$f" ]; then
      chmod 600 "$f" || return 1
    fi
  done
  if [ -d "$TARGET_HOME/.9router" ]; then
    find "$TARGET_HOME/.9router" -type f \
      \( -name 'jwt-secret' -o -name 'cli-secret' -o -name 'thinking-cache.key' -o -name 'machine-id' \) \
      -exec chmod 600 {} + 2>/dev/null || true
  fi

  if [ -d "$stage/repo-wip" ]; then
    local dest="$TARGET_HOME/restore/repo-wip-$snapshot_id"
    mkdir -p "$TARGET_HOME/restore" || return 1
    rm -rf "$dest" || return 1
    cp -a "$stage/repo-wip" "$dest" || return 1
    echo -e "${C_YELLOW}[INFO] Perubahan repo belum di-commit diekstrak ke: ${dest} (tidak diterapkan otomatis)${C_NC}"
  fi

  if [ "$(id -u)" -eq 0 ] && id runner >/dev/null 2>&1 && [ "$TARGET_HOME" = "/home/runner" ]; then
    chown -R runner:runner \
      "$TARGET_HOME/.local/share/opencode" \
      "$TARGET_HOME/.config/opencode" \
      "$TARGET_HOME/.local/state/opencode" \
      "$TARGET_HOME/.9router" \
      "$TARGET_HOME/restore" 2>/dev/null || true
  fi

  RESTORED_SNAPSHOT_ID="$snapshot_id"
  return 0
}

attempt_restore() {
  local label="$1" enc_name="$2" sha_name="$3"
  local enc="$WORK/${label}.enc"
  local shafile="$WORK/${label}.sha256"
  local archive="$WORK/${label}.tar.gz"
  local stage="$WORK/stage-${label}"
  local code expected actual

  if ! code="$(state_download_api_file "$REPO" "$enc_name" "$BRANCH" "$enc" "$TOKEN")"; then
    state_warn "Gagal mengunduh snapshot ${label} (error jaringan)."
    return 1
  fi
  if [ "$code" = "404" ]; then
    state_info "Snapshot ${label} belum ada di branch ${BRANCH}."
    return 2
  fi
  if [ "$code" != "200" ]; then
    state_warn "Gagal mengunduh snapshot ${label} (HTTP ${code})."
    return 1
  fi

  if ! code="$(state_download_api_file "$REPO" "$sha_name" "$BRANCH" "$shafile" "$TOKEN")"; then
    state_warn "Gagal mengunduh checksum ${label}."
    return 1
  fi
  if [ "$code" != "200" ]; then
    state_warn "Checksum snapshot ${label} tidak tersedia (HTTP ${code})."
    return 1
  fi

  if ! expected="$(state_read_sha_file "$shafile")"; then
    state_warn "Format checksum snapshot ${label} tidak valid."
    return 1
  fi
  actual="$(state_sha256_file "$enc")"
  if [ "$expected" != "$actual" ]; then
    state_warn "Checksum snapshot ${label} tidak cocok."
    return 1
  fi

  if ! state_decrypt_file "$enc" "$archive" "$PASSPHRASE"; then
    state_warn "Dekripsi snapshot ${label} gagal (passphrase salah atau arsip rusak)."
    return 1
  fi
  if ! state_archive_is_safe "$archive"; then
    state_warn "Arsip snapshot ${label} tidak valid/tidak aman."
    return 1
  fi

  rm -rf "$stage"
  mkdir -p "$stage"
  if ! tar -xzf "$archive" -C "$stage"; then
    state_warn "Ekstraksi arsip snapshot ${label} gagal."
    return 1
  fi
  if [ ! -f "$stage/meta/manifest.txt" ] || [ ! -d "$stage/home" ]; then
    state_warn "Struktur arsip snapshot ${label} tidak dikenali."
    return 1
  fi
  if ! restore_stage "$stage"; then
    state_warn "Penyalinan state snapshot ${label} ke home gagal."
    return 1
  fi
  RESTORED_GENERATION="$label"
  return 0
}

LATEST_RC=0
attempt_restore latest "$OPENCODE_STATE_ENC_FILE" "$OPENCODE_STATE_SHA_FILE" || LATEST_RC=$?
if [ "$LATEST_RC" -eq 0 ]; then
  echo -e "${C_GREEN}[OK] Restore state OpenCode berhasil (latest, snapshot ${RESTORED_SNAPSHOT_ID}).${C_NC}"
  exit 0
fi

if [ "$LATEST_RC" -ne 2 ]; then
  echo -e "${C_YELLOW}[WARN] Snapshot latest gagal; mencoba generation previous...${C_NC}"
else
  echo -e "${C_YELLOW}[INFO] Mencoba generation previous...${C_NC}"
fi

PREV_RC=0
attempt_restore previous "$OPENCODE_STATE_PREV_ENC_FILE" "$OPENCODE_STATE_PREV_SHA_FILE" || PREV_RC=$?
if [ "$PREV_RC" -eq 0 ]; then
  echo -e "${C_GREEN}[OK] Restore state OpenCode berhasil (previous, snapshot ${RESTORED_SNAPSHOT_ID}).${C_NC}"
  exit 0
fi

if [ "$LATEST_RC" -eq 2 ] && [ "$PREV_RC" -eq 2 ]; then
  echo -e "${C_YELLOW}[INFO] Belum ada snapshot state OpenCode di repo backup; mulai dari state baru.${C_NC}"
  exit 0
fi

echo "::warning::Restore state OpenCode gagal (latest & previous); workflow lanjut dengan state baru."
exit 0
