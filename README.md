# BEKANSI FURNITURE ERP

## Phase 1 status

**Phase 1: NOT ACCEPTED for owner sign-off. Phase 2: IN PROGRESS.** Local
verification covers PostgreSQL migrations 001-017, signed-context isolation,
database RBAC and audit, plus the first branch-scoped warehouse master-data API
slice. Supabase is not configured; no production system or data was accessed.
The warehouse API is exercised with local test JWT/JWKS credentials, not a live
provider. Generic approvals/idempotency are not integrated with financial,
inventory, order, or sales posting modules.

## Local PostgreSQL migrations

PostgreSQL 17.12 is available on loopback at `127.0.0.1:55432`. The migration
runner checks SHA-256 journal values and applies each migration and journal
entry in one transaction. Run it with a local administrator connection only:

```powershell
$env:PATH = 'C:\PG17V2\pgsql\bin;' + $env:PATH
$databaseUrl = 'postgresql://postgres@127.0.0.1:55432/<local_database>'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\run-migrations.ps1 -DatabaseUrl $databaseUrl
```

Use an isolated local database for tests; do not point this command at a
production service. Existing files are skipped only when their SHA-256 value
matches the migration journal. Never edit an applied migration; add a new
ordered migration instead.

## Real PostgreSQL security tests

The test fixture writes deterministic, test-only tenant/user/role records and
installs a known test-only HMAC key. Never run it in a production or shared
database. Create a fresh database whose name begins with
`bekansi_phase1_remediation_verify_`, apply migrations, then seed fixtures:

```powershell
$databaseUrl = 'postgresql://postgres@127.0.0.1:55432/bekansi_phase1_remediation_verify_<suffix>'
& 'C:\PG17V2\pgsql\bin\psql.exe' -h 127.0.0.1 -p 55432 -U postgres -d postgres -w -c 'CREATE DATABASE bekansi_phase1_remediation_verify_<suffix>'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\run-migrations.ps1 -DatabaseUrl $databaseUrl
& 'C:\PG17V2\pgsql\bin\psql.exe' $databaseUrl -X -v ON_ERROR_STOP=1 -f .\database\tests\phase1-fixtures.sql
```

For adversarial SQL policy tests, run:

```powershell
& 'C:\PG17V2\pgsql\bin\psql.exe' $databaseUrl -X -v ON_ERROR_STOP=1 -f .\database\tests\phase1-tenancy-security.sql
& 'C:\PG17V2\pgsql\bin\psql.exe' $databaseUrl -X -v ON_ERROR_STOP=1 -f .\database\tests\phase1-rbac.sql
& 'C:\PG17V2\pgsql\bin\psql.exe' $databaseUrl -X -v ON_ERROR_STOP=1 -f .\database\tests\phase1-claim-trust-boundary.sql
& 'C:\PG17V2\pgsql\bin\psql.exe' $databaseUrl -X -v ON_ERROR_STOP=1 -f .\database\tests\phase1-audit-owner.sql
& 'C:\PG17V2\pgsql\bin\psql.exe' $databaseUrl -X -v ON_ERROR_STOP=1 -f .\database\tests\phase1-audit-order.sql
```

The application integration tests use the restricted local `bekansi_app`
connection in the ignored `.env.local`; the helper enforces loopback host,
database-name prefix, and role before connecting:

```powershell
$env:PHASE1_SECURITY_DATABASE_NAME = 'bekansi_phase1_remediation_verify_<suffix>'
npm.cmd run test:postgres
Remove-Item Env:PHASE1_SECURITY_DATABASE_NAME
```

The local PostgreSQL configuration currently trusts loopback connections.
This is a workstation-only residual risk; do not expose the listener beyond
loopback or reuse this authentication setup for a shared/production system.
No machine-level configuration was changed during this task.

## Application checks

```powershell
npm.cmd test
npm.cmd run test:postgres
npm.cmd run lint
npm.cmd run typecheck
npm.cmd run build
npm.cmd audit
```

The API requires `SUPABASE_URL`, `TENANT_CONTEXT_SIGNING_KEY`, and a matching
key provisioned in `app_private.tenant_context_keys`. It validates provider
JWKS by default; `SUPABASE_JWT_SECRET` selects legacy HS256 validation when
explicitly configured. No real auth provider or runtime signing secret is
configured in this workspace; the API fails closed until an owner provisions
approved local settings. Never commit or include secret values in reports.

## Phase 2 warehouse API

The first Phase 2 backend slice supports authenticated warehouse listing and
creation for the caller's selected branch:

- `GET /api/v1/warehouses`
- `POST /api/v1/warehouses` with `{ "code": "...", "name": "..." }`

Both require a valid bearer JWT, `x-tenant-id`, and an authorized `x-branch-id`.
Creation also requires the `warehouse.manage` permission. Database functions
enforce authorization, and warehouse inserts generate audit events. The
runtime role has no direct table DML. No warehouse user interface, location
hierarchy, stock balance, or movement workflow is implemented yet.

## Evidence reports

- [DEPLOYMENT.md](./DEPLOYMENT.md)
- [PHASE1_AUDIT_REPORT.md](./PHASE1_AUDIT_REPORT.md)
- [PHASE1_SECURITY_REMEDIATION_REPORT.md](./PHASE1_SECURITY_REMEDIATION_REPORT.md)
- [PHASE1_VERIFICATION_REPORT.md](./PHASE1_VERIFICATION_REPORT.md)
- [POSTGRESQL_MIGRATION_REPORT.md](./POSTGRESQL_MIGRATION_REPORT.md)
- [TENANT_ISOLATION_TEST_REPORT.md](./TENANT_ISOLATION_TEST_REPORT.md)
- [RBAC_SECURITY_REPORT.md](./RBAC_SECURITY_REPORT.md)
- [MAKER_CHECKER_TEST_REPORT.md](./MAKER_CHECKER_TEST_REPORT.md)
- [IDEMPOTENCY_TEST_REPORT.md](./IDEMPOTENCY_TEST_REPORT.md)
- [AUDIT_INTEGRITY_REPORT.md](./AUDIT_INTEGRITY_REPORT.md)
- [NEXTJS_BUILD_REPORT.md](./NEXTJS_BUILD_REPORT.md)
- [PHASE2_READINESS_REPORT.md](./PHASE2_READINESS_REPORT.md)
- [PHASE2_IMPLEMENTATION_REPORT.md](./PHASE2_IMPLEMENTATION_REPORT.md)
- [PHASE2_DATABASE_REPORT.md](./PHASE2_DATABASE_REPORT.md)
- [PHASE2_TEST_REPORT.md](./PHASE2_TEST_REPORT.md)
- [PRODUCTION_READINESS_CHECKLIST.md](./PRODUCTION_READINESS_CHECKLIST.md)
- [KEY_MANAGEMENT_RUNBOOK.md](./KEY_MANAGEMENT_RUNBOOK.md)
- [DEVELOPMENT_STATUS.md](./DEVELOPMENT_STATUS.md)

The current UI is a foundation screen, not a complete ERP. Phase 2 has begun
with the protected warehouse API only. The Pages deployment was replaced with
CI because this server-backed application is not compatible with static-only
hosting; see [DEPLOYMENT.md](./DEPLOYMENT.md) for the production target and
remaining setup requirements. No production deployment or data access was
performed.
