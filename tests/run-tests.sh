#!/usr/bin/env bash
# Smoke tests for the cron backup scripts.
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TMP_DIR=$(mktemp -d)
trap 'rm -rf -- "${TMP_DIR}"' EXIT

assert_eq() {
  local label=$1 expected=$2 actual=$3
  if [ "$expected" = "$actual" ]; then
    printf 'ok   %s\n' "$label"
  else
    printf 'FAIL %s (expected %s, got %s)\n' "$label" "$expected" "$actual"
    exit 1
  fi
}

printf '# syntax\n'
bash -n "${ROOT_DIR}/bin/cron-backup"
bash -n "${ROOT_DIR}/lib/backup_lib.sh"
assert_eq "scripts parse" "0" "0"

printf '# config shapes\n'
python3 - "${ROOT_DIR}" <<'PY'
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
schema = json.loads((root / "schema" / "backup.schema.json").read_text())
assert schema["type"] == "object"
assert schema["additionalProperties"] is False
assert set(schema["required"]) == {"source", "dest"}

values = {}
for line in (root / "config" / "backup.yml").read_text().splitlines():
    line = line.strip()
    if not line or line.startswith("#"):
        continue
    key, _, raw = line.partition(":")
    values[key.strip()] = raw.strip()
assert {"source", "dest", "keep"} <= set(values)
assert values["keep"].isdigit() and int(values["keep"]) >= 1
PY
assert_eq "config parses" "0" "0"

printf '# dry run\n'
mkdir -p "${TMP_DIR}/data"
printf 'alpha\n' > "${TMP_DIR}/data/alpha.txt"
out=$("${ROOT_DIR}/bin/cron-backup" --dry-run --source "${TMP_DIR}/data" --dest "${TMP_DIR}/arch" --keep 2)
case $out in
  *"dry run"*) printf 'ok   dry run reports plan\n' ;;
  *) printf 'FAIL dry run output: %s\n' "$out"; exit 1 ;;
esac
if [ -d "${TMP_DIR}/arch" ]; then
  printf 'FAIL dry run created the dest dir\n'
  exit 1
else
  printf 'ok   dry run writes nothing\n'
fi

printf '# backup pass\n'
"${ROOT_DIR}/bin/cron-backup" --source "${TMP_DIR}/data" --dest "${TMP_DIR}/arch" --keep 2 >/dev/null
count=$(find "${TMP_DIR}/arch" -maxdepth 1 -name '*.tar.gz' | wc -l | tr -d ' ')
assert_eq "archive created" "1" "$count"

printf '# retention\n'
for _ in 1 2 3; do
  sleep 1
  "${ROOT_DIR}/bin/cron-backup" --source "${TMP_DIR}/data" --dest "${TMP_DIR}/arch" --keep 2 >/dev/null
done
count=$(find "${TMP_DIR}/arch" -maxdepth 1 -name '*.tar.gz' | wc -l | tr -d ' ')
assert_eq "retention keeps two" "2" "$count"

printf '# lock contention\n'
mkdir -p "${TMP_DIR}/lock"
printf '%s\n' "$$" > "${TMP_DIR}/lock/pid"
out=$(BACKUP_LOCK_DIR="${TMP_DIR}/lock" "${ROOT_DIR}/bin/cron-backup" --source "${TMP_DIR}/data" --dest "${TMP_DIR}/arch" --keep 2)
case $out in
  *"another backup"*) printf 'ok   active lock skips run\n' ;;
  *) printf 'FAIL lock output: %s\n' "$out"; exit 1 ;;
esac

printf '# stale lock\n'
mkdir -p "${TMP_DIR}/stale"
printf '999999\n' > "${TMP_DIR}/stale/pid"
BACKUP_LOCK_DIR="${TMP_DIR}/stale" "${ROOT_DIR}/bin/cron-backup" --source "${TMP_DIR}/data" --dest "${TMP_DIR}/arch2" --keep 2 >/dev/null
count=$(find "${TMP_DIR}/arch2" -maxdepth 1 -name '*.tar.gz' | wc -l | tr -d ' ')
assert_eq "stale lock recovered" "1" "$count"
if [ -d "${TMP_DIR}/stale" ]; then
  printf 'FAIL stale lock left behind\n'
  exit 1
else
  printf 'ok   lock released after run\n'
fi

printf 'all checks passed\n'
