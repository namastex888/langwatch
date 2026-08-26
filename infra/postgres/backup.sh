#!/usr/bin/env bash
set -euo pipefail

umask 077

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
COMPOSE_FILE="$REPO_ROOT/infra/compose.yml"
DOCKER_BIN="${DOCKER_BIN:-docker}"

usage() {
  printf 'Usage: %s [OUTPUT_FILE]\n' "${0##*/}" >&2
}

if [[ $# -gt 1 ]]; then
  usage
  exit 64
fi

if [[ $# -eq 1 ]]; then
  output_file="$1"
else
  backup_dir="$REPO_ROOT/backups/postgres"
  output_file="$backup_dir/langwatch-postgres-$(date -u +%Y%m%dT%H%M%SZ).dump"
fi

if [[ -e "$output_file" ]]; then
  printf 'Refusing to overwrite existing backup: %s\n' "$output_file" >&2
  exit 1
fi

output_dir="$(dirname "$output_file")"
mkdir -p "$output_dir"
temporary_file="$(mktemp "$output_dir/.postgres-backup.XXXXXX")"
cleanup() {
  rm -f "$temporary_file"
}
trap cleanup EXIT HUP INT TERM

compose=("$DOCKER_BIN" compose -f "$COMPOSE_FILE" --project-directory "$REPO_ROOT")

printf 'Creating PostgreSQL backup...\n' >&2
"${compose[@]}" exec -T postgres \
  pg_dump --username=prisma --dbname=mydb --format=custom --no-owner --no-acl \
  >"$temporary_file"

if [[ ! -s "$temporary_file" ]]; then
  printf 'Backup failed: pg_dump produced an empty file.\n' >&2
  exit 1
fi

# A successful pg_dump exit is not enough: have pg_restore parse the archive
# before making it visible as a completed backup.
if ! "${compose[@]}" exec -T postgres pg_restore --list <"$temporary_file" >/dev/null; then
  printf 'Backup failed: pg_restore could not validate the dump.\n' >&2
  exit 1
fi

chmod 600 "$temporary_file"
mv "$temporary_file" "$output_file"
trap - EXIT HUP INT TERM
printf 'Backup created and validated: %s\n' "$output_file"
