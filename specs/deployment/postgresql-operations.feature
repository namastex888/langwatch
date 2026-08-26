Feature: Hardened PostgreSQL operations for the self-hosted Compose deployment

  As a self-hosted LangWatch operator
  I want PostgreSQL credentials, host access, backups, and restores to fail safely
  So that the deployment does not ship a default database password or an untested recovery path

  @integration
  Scenario: Compose requires one deployment-provided PostgreSQL password
    Given the deployment environment does not define POSTGRES_PASSWORD
    When the self-hosted Compose configuration is rendered
    Then rendering fails with an actionable missing-password error
    And no default PostgreSQL password is present in the Compose file
    And the app, workers, and PostgreSQL service use the deployment-provided password

  @integration
  Scenario: PostgreSQL retains its existing storage and is exposed only on loopback
    Given a deployment provides POSTGRES_PASSWORD
    When the self-hosted Compose configuration is rendered
    Then PostgreSQL uses the postgres:16 image
    And host port 5432 is bound only to 127.0.0.1
    And the existing db-data volume remains mounted at /var/lib/postgresql/data

  @integration
  Scenario: A backup is private and validated before publication
    Given the PostgreSQL service can produce a valid custom-format dump
    When an operator runs the backup tool
    Then the backup is written with owner-only permissions
    And pg_restore validates the temporary dump before it is published
    And the database password is not passed on the command line

  @regression
  Scenario: Default PostgreSQL backups are excluded from version control
    Given the backup tool's default destination is inside the repository
    When an operator creates a default PostgreSQL backup
    Then Git ignores the backup directory at the repository root
    And similarly named backup directories elsewhere remain unaffected

  @regression
  Scenario: Relevant changes execute the PostgreSQL deployment CI gate
    Given PostgreSQL deployment files are changed in a pull request
    When the application workflow detects changed paths
    Then the PostgreSQL deployment test job runs
    And non-pull-request events force the gate to run

  @integration
  Scenario: Restore refuses unsafe input or active application writers
    Given an operator selects a PostgreSQL backup
    When the backup is invalid, confirmation is absent, or app writers are running
    Then the restore tool exits without restoring data
    And a confirmed valid backup with stopped writers is restored in one transaction
