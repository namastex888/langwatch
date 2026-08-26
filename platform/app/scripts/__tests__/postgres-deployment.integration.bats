#!/usr/bin/env bats

TEST_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../../../.." && pwd)"
COMPOSE_FILE="$TEST_ROOT/infra/compose.yml"
BACKUP_SCRIPT="$TEST_ROOT/infra/postgres/backup.sh"
RESTORE_SCRIPT="$TEST_ROOT/infra/postgres/restore.sh"
FAKE_DOCKER="$TEST_ROOT/platform/app/scripts/__tests__/fixtures/fake-postgres-docker.sh"

setup() {
  TEST_DIR="$(mktemp -d)"
  export DOCKER_LOG="$TEST_DIR/docker.log"
  : >"$DOCKER_LOG"
  COMPOSE_PROJECT_DIR="$TEST_DIR/project"
  mkdir -p "$COMPOSE_PROJECT_DIR/platform/app"
  : >"$COMPOSE_PROJECT_DIR/platform/app/.env"
}

teardown() {
  rm -rf "$TEST_DIR"
}

# @scenario "Compose requires one deployment-provided PostgreSQL password"
@test "compose requires one password and shares it across database clients" {
  run env -u POSTGRES_PASSWORD docker compose --env-file /dev/null \
    -f "$COMPOSE_FILE" --project-directory "$COMPOSE_PROJECT_DIR" config --quiet
  [ "$status" -ne 0 ]
  [[ "$output" == *"Set POSTGRES_PASSWORD in the deployment .env"* ]]

  config_json="$TEST_DIR/compose.json"
  POSTGRES_PASSWORD=test-only-not-a-secret docker compose --env-file /dev/null \
    -f "$COMPOSE_FILE" --project-directory "$COMPOSE_PROJECT_DIR" config --format json \
    >"$config_json"

  node - "$config_json" <<'NODE'
const fs = require("node:fs");
const config = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
const expected = "test-only-not-a-secret";
if (config.services.postgres.environment.POSTGRES_PASSWORD !== expected) process.exit(1);
for (const service of ["app", "workers"]) {
  const url = new URL(config.services[service].environment.DATABASE_URL);
  if (url.password !== expected) process.exit(1);
}
NODE

  ! grep -q 'POSTGRES_PASSWORD: prisma' "$COMPOSE_FILE"
}

# @scenario "PostgreSQL retains its existing storage and is exposed only on loopback"
@test "rendered postgres keeps version, volume, and loopback-only port" {
  config_json="$TEST_DIR/compose.json"
  POSTGRES_PASSWORD=test-only-not-a-secret docker compose --env-file /dev/null \
    -f "$COMPOSE_FILE" --project-directory "$COMPOSE_PROJECT_DIR" config --format json \
    >"$config_json"

  node - "$config_json" <<'NODE'
const fs = require("node:fs");
const config = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
const postgres = config.services.postgres;
if (postgres.image !== "postgres:16@sha256:e17e86066e5ef83e0952a9347f5c792b7ece00972e2aa787a6986f471b3dd3d5") process.exit(1);
const port = postgres.ports.find(({ target }) => target === 5432);
if (!port || port.published !== "5432" || port.host_ip !== "127.0.0.1") process.exit(1);
const volume = postgres.volumes.find(({ target }) => target === "/var/lib/postgresql/data");
if (!volume || volume.type !== "volume" || !volume.source.endsWith("db-data")) process.exit(1);
NODE
}

# @scenario "A backup is private and validated before publication"
@test "backup validates a private temporary archive before publishing it" {
  output_file="$TEST_DIR/langwatch.dump"
  run env DOCKER_BIN="$FAKE_DOCKER" "$BACKUP_SCRIPT" "$output_file"
  [ "$status" -eq 0 ]
  [ -s "$output_file" ]
  [ "$(stat -c '%a' "$output_file")" = "600" ]
  grep -q 'pg_dump --username=prisma --dbname=mydb --format=custom' "$DOCKER_LOG"
  grep -q 'pg_restore --list' "$DOCKER_LOG"
  ! grep -qi 'password' "$DOCKER_LOG"
}

# @scenario "Default PostgreSQL backups are excluded from version control"
@test "default postgres backup directory is ignored only at repository root" {
  run git -C "$TEST_ROOT" check-ignore -v --no-index backups/postgres/probe.dump
  [ "$status" -eq 0 ]
  [[ "$output" == *".gitignore:"* ]]
  [[ "$output" == *"/backups/postgres/"* ]]

  run git -C "$TEST_ROOT" check-ignore -q --no-index nested/backups/postgres/probe.dump
  [ "$status" -eq 1 ]
}

# @scenario "Relevant changes execute the PostgreSQL deployment CI gate"
@test "postgres deployment changes reach an exposed and forceable CI gate" {
  run python3 - "$TEST_ROOT" <<'PYTHON'
import sys
from pathlib import Path

import yaml

root = Path(sys.argv[1])
workflow = yaml.safe_load((root / ".github/workflows/langwatch-app-ci.yml").read_text())
detector = yaml.safe_load((root / ".github/actions/detect-changes/action.yml").read_text())
changes = workflow["jobs"]["changes"]
detect = next(step for step in changes["steps"] if step.get("id") == "detect")
filters = yaml.safe_load(detect["with"]["filters"])
key = "postgres-deployment"
expected_paths = [
    "infra/compose.yml",
    "infra/postgres/**",
    "platform/app/scripts/__tests__/postgres-deployment.integration.bats",
    "platform/app/scripts/__tests__/fixtures/fake-postgres-docker.sh",
    "specs/deployment/postgresql-operations.feature",
]

assert key in filters, f"{key} path filter is missing"
for changed_path in expected_paths:
    assert changed_path in filters[key], f"{changed_path} cannot trigger {key}"
assert key in detector["outputs"], f"{key} composite-action output is not declared"
value = detector["outputs"][key]["value"]
assert f"steps.filter.outputs.{key}" in value, f"{key} does not expose PR diff output"
assert f"steps.force.outputs.{key}" in value, f"{key} does not expose forced output"
force = next(step for step in detector["runs"]["steps"] if step.get("id") == "force")["run"]
assert f"{key}=true" in force, f"{key} is not forced true for non-PR events"
assert f"steps.detect.outputs.{key}" in changes["outputs"][key], f"changes job does not expose {key}"
gate = workflow["jobs"][key]
assert f"needs.changes.outputs.{key} == 'true'" in gate["if"], f"{key} job does not consume its change output"
assert any(step.get("run") == "pnpm test:postgres-deployment" for step in gate["steps"]), f"{key} job does not run the focused suite"
PYTHON
  [ "$status" -eq 0 ]
}

# @scenario "Restore refuses unsafe input or active application writers"
@test "restore rejects unsafe requests and restores confirmed valid input atomically" {
  valid_backup="$TEST_DIR/valid.dump"
  invalid_backup="$TEST_DIR/invalid.dump"
  printf 'PGDMP-valid' >"$valid_backup"
  printf 'not-a-dump' >"$invalid_backup"

  run env DOCKER_BIN="$FAKE_DOCKER" "$RESTORE_SCRIPT" "$valid_backup"
  [ "$status" -eq 64 ]
  ! grep -q 'restore-invoked' "$DOCKER_LOG"

  run env DOCKER_BIN="$FAKE_DOCKER" "$RESTORE_SCRIPT" --confirm "$invalid_backup"
  [ "$status" -ne 0 ]
  [[ "$output" == *"not a valid PostgreSQL custom-format dump"* ]]
  ! grep -q 'restore-invoked' "$DOCKER_LOG"

  run env DOCKER_BIN="$FAKE_DOCKER" FAKE_RUNNING_WRITERS=app \
    "$RESTORE_SCRIPT" --confirm "$valid_backup"
  [ "$status" -ne 0 ]
  [[ "$output" == *"stop app and workers first"* ]]
  ! grep -q 'restore-invoked' "$DOCKER_LOG"

  run env DOCKER_BIN="$FAKE_DOCKER" "$RESTORE_SCRIPT" --confirm "$valid_backup"
  [ "$status" -eq 0 ]
  grep -q 'restore-invoked' "$DOCKER_LOG"
  grep -q -- '--clean --if-exists --no-owner --no-acl --exit-on-error --single-transaction' "$DOCKER_LOG"
  ! grep -qi 'password' "$DOCKER_LOG"
}
