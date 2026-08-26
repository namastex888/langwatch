# PostgreSQL backup and restore

This runbook applies to the PostgreSQL service in `infra/compose.yml`. It keeps
the existing `db-data` volume and creates logical, custom-format dumps that can
be checked with `pg_restore` before use.

## Deployment password

Create a repository-root `.env` on the deployment host. `.env` is gitignored.
Use a URL-safe secret because the same value is interpolated into `DATABASE_URL`:

```bash
umask 077
printf 'POSTGRES_PASSWORD=%s\n' "$(openssl rand -hex 32)" > .env
```

Compose refuses to render when `POSTGRES_PASSWORD` is missing. Validate from the
repository root without printing the rendered configuration (which contains the
secret):

```bash
docker compose -f infra/compose.yml --project-directory . config --quiet
```

Changing `POSTGRES_PASSWORD` after PostgreSQL has initialized does **not** rotate
the password stored in the existing database. Rotate it in PostgreSQL first,
then update `.env` and recreate the dependent containers.

PostgreSQL remains reachable by other services on the Compose network. Host
access is published only at `127.0.0.1:5432`.

## Backup

The backup tool uses `pg_dump` inside the running `postgres` service, validates
the resulting custom archive with `pg_restore --list`, and only then atomically
publishes it with mode `0600`.

```bash
./infra/postgres/backup.sh
# Or choose a destination:
./infra/postgres/backup.sh /secure/backups/langwatch-postgres.dump
```

The default destination is `backups/postgres/` under the repository. That
repository-root directory is anchored in `.gitignore` because dumps can contain
customer data; verify the protection with
`git check-ignore backups/postgres/<name>.dump` before changing the destination.
Copy the validated dump to durable off-host storage and apply
retention/encryption rules appropriate to your deployment. A backup left only
on the database host is not a disaster-recovery backup.

## Restore

A restore is destructive: the tool cleans objects represented in the archive
before recreating them. Schedule downtime and take a fresh backup first.

From the repository root:

```bash
# 1. Stop application writers; leave postgres running.
docker compose -f infra/compose.yml --project-directory . stop app workers

# 2. Restore. The explicit flag prevents accidental invocation.
./infra/postgres/restore.sh --confirm /secure/backups/langwatch-postgres.dump

# 3. Bring writers back and inspect health/logs.
docker compose -f infra/compose.yml --project-directory . up -d app workers
docker compose -f infra/compose.yml --project-directory . ps
```

The restore tool refuses to continue when confirmation is absent, the file is
empty or invalid, or either `app` or `workers` is still running. The database
restore uses `--exit-on-error --single-transaction`, so a SQL error rolls back
the restore rather than publishing a partial logical state.

Practice this procedure against an isolated Compose project and verify login,
project listing, and recent trace access before relying on a backup policy. Do
not test a restore against the production `db-data` volume.
