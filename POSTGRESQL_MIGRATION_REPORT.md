# PostgreSQL Migration Report

**Status: PASS for local PostgreSQL 17.12 execution of migrations 001-017.**
Production compatibility is NOT VERIFIED.

## Environment and scope

- Server: PostgreSQL **17.12**, loopback only at `127.0.0.1:55432`.
- Client: `psql (PostgreSQL) 17.12` at
  `C:\PG17V2\pgsql\bin\psql.exe`; it is not on the process PATH.
- `pg_isready` reported `127.0.0.1:55432 - accepting connections`.
- The server is a local process, not a registered Windows PostgreSQL service;
  Docker was unavailable.
- Existing local databases `bekansi_dev` and `bekansi_dev_clean`, plus prior
  isolated verification databases, were advanced through migrations 016-017
  with local administrator access.
- Four isolated fresh local verification databases are verified with migrations
  001-017. The latest was initialized from an empty database and fixture-loaded.
- No production database or external service was accessed.

**Important local configuration risk:** `C:\PG17V2\data\pg_hba.conf` allows
`trust` authentication on loopback for all roles. The database is bound only
to loopback, but local processes can connect as `postgres` without a password.
This configuration was inspected and left unchanged; it must not be used for
shared or production environments.

## Final schema inventory

On `bekansi_phase1_remediation_verify_phase2_20261229`:

| Catalog item | Count |
|---|---:|
| Public tables (including migration journal) | 15 |
| Constraints | 83 |
| Indexes | 42 |
| RLS policies | 39 |
| RLS-enabled public tables | 14 |
| `FORCE ROW LEVEL SECURITY` tables | 0 |

`bekansi_app` and `bekansi_runtime` were both inspected and are not superusers,
do not have `CREATEDB`/`CREATEROLE`, and do not have `BYPASSRLS`.

## Recorded SHA-256 values

The migration runner recomputes these file hashes and compares them to
`schema_migrations` before it skips or applies any migration.

| Migration | SHA-256 |
|---|---|
| `001_core_tenancy.sql` | `bd883c84d6664b8953fa2431b251a388c98c4d2ebbc3966caab71b79040964e1` |
| `002_identity_and_rbac.sql` | `c8d83758af696b11785a9a4319d67d2c9ab134563c459b2bd367001aacb5ba36` |
| `003_governance_and_audit.sql` | `3c0d1c6e34ace4e2f9cdb0d039244f10e76cddb1bf9ed246810d80b1c6f182b1` |
| `004_rbac_hardening.sql` | `d8740f66938332d9d4bd6423740f71246eb0a44c1ea39689679e2ae91fa6f842` |
| `005_rbac_self_grant_protection.sql` | `d59c19aad74e5ad1ec7897548fd000c5566c1614dd15c071a9c887e03666e591` |
| `006_audit_actor_binding.sql` | `deed8c3c8dc806ad4e982cdf883efa8b24f3b1b157e2de82d10f1d8e77d5a067` |
| `007_audit_chain_ordering.sql` | `fff50f9132fc610dfacb593ac093409abc8257513e726853f92b27c92fd5f63e` |
| `008_audit_order_visibility.sql` | `bdab3dc3e2c4cd418c65c0c03661833171fa784334388b14e7c47e768e5276f3` |
| `009_audit_verifier_tenant_scope.sql` | `60f78227df216f47fc580560807f140068d1ed65927c5bc2d15ced30b3025dc7` |
| `010_signed_context_and_branch_access.sql` | `79d25e3a483c6952cc5540dbfc6a0a0048cf6a90ab9c4a56daa8d285ff6342c5` |
| `011_transactional_audit.sql` | `c98c17451517a39492ec4cdd9a49e8bbe2ae38c86fd9deeec46548e00c86e2b4` |
| `012_approval_idempotency.sql` | `c89914b26d20543745095f0eea3eeca5a0c61d9e4c89f0d3123aa8063471cf5d` |
| `013_audit_database_principal.sql` | `15e5ceef2565fb5286561ea3478dac7a69058193ebf38514f3292450f24cc139` |
| `014_signed_context_hmac_type.sql` | `900ed77dcf3d24a2ef500f5bbef7651e61ba15e890df429701582a6563f758cb` |
| `015_role_permission_tenant_audit.sql` | `814bb0f4afb5209e51fb5f7aaf486a1cba0fa628b633c65d6afe5e515b078990` |
| `016_warehouse_master_data.sql` | `9b60ae7929d79fc289c7626a86444932d602064c98d38c8f69e207a61027f28c` |
| `017_warehouse_function_scope.sql` | `6dd51031f36ea1f6080541ae3a474a1afbe48c5654b6f03964f08a57f6ec7b16` |

## Execution and recovery results

- Migrations 001-017 applied transactionally on a fresh PostgreSQL 17 database.
- A new empty database completed all 17 migrations from clean state and loaded
  fixtures.
- Rerunning the migration runner on that database skipped all 17 matching
  hashes; migrations 016-017 were also applied and checksum-verified on both
  existing development databases and prior isolated verification databases.
- A temporary, disposable migration intentionally raised `division by zero`.
  The runner exited nonzero; catalog and journal checks confirmed its table
  and migration record were both rolled back (`true|true`). The probe file was
  removed, and no failed migration remains in the project.
- A disposable database journal hash for migration 014 was changed to an
  invalid value. The runner stopped with
  `Migration checksum mismatch: 014_signed_context_hmac_type.sql`. The original
  hash was restored; a subsequent rerun skipped all migrations.
- During the first signed-context integration attempt, PostgreSQL rejected
  `public.hmac(text, bytea, text)`. Migration 014 corrects the call to use
  UTF-8 bytea input. The migration file 010 was not rewritten.
- Direct PostgreSQL SQL suites for tenancy, RBAC, unsigned-claim resistance,
  append-only owner behavior, and 30-event same-transaction ordering passed.
- Role deletion initially exposed a cascade-audit defect: the audit trigger
  looked up the parent role after PostgreSQL had removed it. Migration 015 adds
  tenant identity to `role_permissions`, enforces `(role_id, tenant_id)` with a
  composite foreign key, and audits directly from the deleted row. Regression
  coverage confirms role deletion commits, permission INSERT/DELETE events
  exist, and the tenant audit chain verifies.
- The first warehouse API run exposed ambiguous PL/pgSQL tenant/branch
  variables in migration 016. Migration 017 corrects the function scope without
  editing 016. The final clean initialization, warehouse API permission/branch
  tests, audit check, and application role privilege checks passed.
- All four automated PostgreSQL integration tests passed on the clean-init
  database after migration 017; all five direct SQL security suites passed.

## Commands executed

```powershell
C:\PG17V2\pgsql\bin\pg_isready.exe -h 127.0.0.1 -p 55432
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\run-migrations.ps1 -DatabaseUrl <loopback URL>
C:\PG17V2\pgsql\bin\psql.exe <loopback URL> -X -v ON_ERROR_STOP=1 -f .\database\tests\phase1-fixtures.sql
npm.cmd run test:postgres
```

The local migration database URL used no embedded password. No credential or
secret value is included in this report.

## Limitations

- Exact compatibility verified only with PostgreSQL 17.12 on this local setup.
- RLS is not forced for table owners; owner/superuser controls remain trusted.
- Loopback trust authentication is a workstation risk and must be hardened by
  the owner before any shared use.
- Backup/restore, point-in-time recovery, external audit export, PostgreSQL
  upgrades, and production migration execution were not run.
