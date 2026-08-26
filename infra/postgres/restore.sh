#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
COMPOSE_FILE="$REPO_ROOT/infra/compose.yml"
DOCKER_BIN="${DOCKER_BIN:-docker}"

usage() {
  printf 'Usage: %s --confirm BACKUP_FILE\n' "${0##*/}" >&2
  printf 'The app and workers services must already be stopped.\n' >&2
}

if [[ $# -ne 2 || "$1" != "--confirm" ]]; then
  usage
  exit 64
fi

backup_file="$2"
if [[ ! -f "$backup_file" || ! -r "$backup_file" || ! -s "$backup_file" ]]; then
  printf 'Restore refused: backup must be a readable, non-empty regular file: %s\n' "$backup_file" >&2
  exit 1
fi

compose=("$DOCKER_BIN" compose -f "$COMPOSE_FILE" --project-directory "$REPO_ROOT")

# Validate before checking deployment state or touching the database.
if ! "${compose[@]}" exec -T postgres pg_restore --list <"$backup_file" >/dev/null; then
  printf 'Restore refused: backup is not a valid PostgreSQL custom-format dump.\n' >&2
  exit 1
fi

running_writers="$("${compose[@]}" ps --status running --services app workers)"
if [[ -n "$running_writers" ]]; then
  printf 'Restore refused: stop app and workers first (running: %s).\n' "$running_writers" >&2
  exit 1
fi

printf 'Restoring PostgreSQL backup: %s\n' "$backup_file" >&2
"${compose[@]}" exec -T postgres \
  pg_restore --username=prisma --dbname=mydb \
  --clean --if-exists --no-owner --no-acl --exit-on-error --single-transaction \
  <"$backup_file"
printf 'Restore completed successfully. Start app and workers, then verify LangWatch health.\n'
