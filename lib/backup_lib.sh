#!/usr/bin/env bash
# Shared helpers for the cron backup entry point.

: "${BACKUP_LOCK_DIR:=/tmp/cron-backup.lock}"

log() {
  printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"
}

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

trim() {
  local value=$1
  value=${value#"${value%%[![:space:]]*}"}
  value=${value%"${value##*[![:space:]]}"}
  printf '%s' "$value"
}

# Read a flat key: value pair from the YAML config without external tools.
config_get() {
  local file=$1 key=$2 line value
  [ -r "$file" ] || return 1
  while IFS= read -r line || [ -n "$line" ]; do
    case $line in
      ''|\#*) continue ;;
      "$key":*)
        value=$(trim "${line#*:}")
        [ -n "$value" ] || return 1
        printf '%s' "$value"
        return 0
        ;;
    esac
  done < "$file"
  return 1
}

# Lock is a directory holding the PID of the running job.
acquire_lock() {
  local dir=$1 owner
  if mkdir -- "$dir" 2>/dev/null; then
    printf '%s\n' "$$" > "${dir}/pid"
    return 0
  fi
  owner=$(cat "${dir}/pid" 2>/dev/null || true)
  if [ -n "$owner" ] && kill -0 "$owner" 2>/dev/null; then
    return 1
  fi
  rm -rf -- "$dir"
  mkdir -- "$dir" || return 1
  printf '%s\n' "$$" > "${dir}/pid"
  return 0
}

release_lock() {
  local dir=$1
  rm -rf -- "$dir"
}

prune_backups() {
  local dir=$1 keep=$2 entry index=0
  local -a archives=()
  while IFS= read -r entry; do
    if [ -n "$entry" ]; then
      archives+=("$entry")
    fi
  done < <(ls -1t -- "${dir}"/*.tar.gz 2>/dev/null || true)
  for entry in "${archives[@]}"; do
    index=$((index + 1))
    if [ "$index" -gt "$keep" ]; then
      rm -f -- "$entry"
      log "pruned $(basename -- "$entry")"
    fi
  done
}

run_backup() {
  local source=$1 dest=$2 keep=$3 stamp archive
  [ -d "$source" ] || die "source directory missing: $source"
  mkdir -p -- "$dest"
  stamp=$(date -u +%Y%m%dT%H%M%SZ)
  archive="${dest}/backup-${stamp}.tar.gz"
  tar -czf "$archive" -C "$(dirname -- "$source")" "$(basename -- "$source")"
  log "created $(basename -- "$archive")"
  prune_backups "$dest" "$keep"
  printf '%s\n' "$archive"
}
