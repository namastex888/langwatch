#!/usr/bin/env bash
set -euo pipefail

printf '%s\n' "$*" >>"$DOCKER_LOG"
arguments=" $* "

if [[ "$arguments" == *" pg_dump "* ]]; then
  printf 'PGDMP-test-archive'
  exit 0
fi

if [[ "$arguments" == *" pg_restore --list "* ]]; then
  archive="$(command cat)"
  [[ "$archive" == PGDMP-* ]]
  exit
fi

if [[ "$arguments" == *" ps --status running --services app workers "* ]]; then
  printf '%s' "${FAKE_RUNNING_WRITERS:-}"
  exit 0
fi

if [[ "$arguments" == *" pg_restore --username=prisma "* ]]; then
  archive="$(command cat)"
  [[ "$archive" == PGDMP-* ]]
  printf 'restore-invoked\n' >>"$DOCKER_LOG"
  exit
fi

printf 'Unexpected fake docker invocation: %s\n' "$*" >&2
exit 99
