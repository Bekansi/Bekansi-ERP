# BEKANSI ERP Development Status

## Executive status

**Phase 1: NOT ACCEPTED for owner sign-off. Phase 2: IN PROGRESS.**
The current owner assignment explicitly authorized Phase 2 to begin while
Phase 1 remains open. No production service, deployment, or live business data
was accessed.

## Workstream status

| Workstream | Status | Evidence / boundary |
|---|---|---|
| Phase 1 security remediation | IN PROGRESS | Local signed identity, tenant/branch RLS, RBAC, transactional audit, and audit cascade corrections are tested; owner-dependent provider/key and operational actions remain |
| Phase 1 operational verification | IN PROGRESS | PostgreSQL 17.12 and local application tests passed; production controls and live provider are NOT VERIFIED |
| Phase 1 owner acceptance | PENDING | Owner review remains required; no acceptance claimed |
| Phase 2 organization | IN PROGRESS | Branch-scoped warehouse master-data API supports list/create with permission checks and auditing |
| Phase 2 master data | NOT STARTED | Customers, suppliers, products, employees, units, and localization are not implemented |
| Phase 2 inventory foundation | NOT STARTED | No stock ledger, balances, transfers, or reservations |
| Phase 2 financial foundation | NOT STARTED | No chart of accounts or financial posting modules |
| Overall project | IN PROGRESS | Only the capabilities listed as verified below are functional |

## Verified locally

- PostgreSQL 17.12 accepts loopback connections at `127.0.0.1:55432`.
- Migrations 001-017 are applied on `bekansi_dev`, `bekansi_dev_clean`, four
  isolated verification databases, and the latest clean-init database.
- Fresh initialization from 001-017, a matching checksum rerun (17 skipped),
  migration 014 checksum mismatch rejection/restoration, and transactional
  failure recovery passed.
- Final recheck initially exited before database access because a fresh shell
  did not have `psql.exe` on `PATH`; rerunning with the PostgreSQL 17 tools
  directory on `PATH` skipped all 17 matching migrations and passed all 4
  PostgreSQL integration tests.
- Latest schema inventory: 15 public tables (including the migration journal),
  83 constraints, 42 indexes, 39 policies, 14 RLS-enabled tables, and no
  `FORCE ROW LEVEL SECURITY`.
- `bekansi_app` and `bekansi_runtime` are not superuser, `CREATEDB`,
  `CREATEROLE`, or `BYPASSRLS`. The app role cannot directly select or insert
  warehouse rows; it can call the explicitly granted security-definer
  functions.
- Tenant A/B isolation, branch membership, unsigned/expired/tampered context,
  role self-grant, role revocation, and platform/approval separation tests
  passed.
- Role deletion with cascading `role_permissions` emits INSERT/DELETE audit
  events and leaves a verifiable tenant chain.
- Warehouse API: authenticated `GET` lists only the selected authorized
  branch; `POST` requires `warehouse.manage`; database constraints enforce
  tenant/branch ownership and unique branch-local codes; inserts are audited.
  Cross-tenant/branch, ordinary-user create, direct table access, duplicates,
  malformed payload, and audit-chain cases passed against real PostgreSQL.
- Five direct SQL security suites passed.
- `npm.cmd run test:postgres`: 4 passed, 0 failed, 0 skipped against the fresh
  001-017 database.
- `npm.cmd test`: 18 passed, 0 failed, 4 skipped by default; the four skipped
  PostgreSQL cases were executed separately and all passed.
- ESLint, TypeScript, and Next.js production build passed. Build includes
  `/api/v1/session` and `/api/v1/warehouses`.
- `npm.cmd audit` and `npm.cmd audit --omit=dev` reported 0 vulnerabilities.
- Local production smoke: homepage HTTP 200; session API without provider
  configuration failed closed with HTTP 503; server was stopped.

## Phase 1 blockers and security limits

- `SUPABASE_URL` and runtime `TENANT_CONTEXT_SIGNING_KEY` are not configured.
  Local JWT/JWKS fixtures do not verify live provider integration or key
  provisioning/rotation; APIs fail closed without approved configuration.
- Local PostgreSQL loopback authentication trusts connections for all roles,
  including `postgres`. This machine-level configuration was not changed.
- Database owners and superusers can bypass RLS or alter triggers/audit data.
  RLS is not forced for table owners.
- Production TLS, deployment, CORS/rate-limiting policy, backup/restore,
  operational monitoring, and vulnerability posture are NOT VERIFIED.
- Generic maker-checker/idempotency primitives are not integrated with sales,
  purchasing, inventory, or finance posting. No tax treatment, opening balances,
  or accounting policy was invented.
- Token revocation behavior with a live identity provider, HMAC constant-time
  comparison, and key rotation were not verified. See the
  [key-management runbook](./KEY_MANAGEMENT_RUNBOOK.md); its procedure is not
  tested and must not be used without owner approval.

## Phase 2 boundary

Migrations 016-017 and the protected warehouse API are the only Phase 2
implementation in this workspace. The module has no browser UI or authentication
provider configuration. Warehouse location hierarchy, editing/deactivation,
stock balances/movements, customers, suppliers, products, workforce,
localization, and finance are NOT IMPLEMENTED. The API was tested with a local
ES256/JWKS fixture and signed PostgreSQL context only.

The initial migration 016 test exposed ambiguous PL/pgSQL tenant/branch
variables. Migration 017 corrects the function scope without editing the
applied migration. Final clean initialization and integration tests passed.

## Commands executed

- `C:\PG17V2\pgsql\bin\pg_isready.exe -h 127.0.0.1 -p 55432`
- `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\run-migrations.ps1 -DatabaseUrl <loopback URL>`
- `psql <loopback URL> -X -v ON_ERROR_STOP=1 -f .\database\tests\phase1-fixtures.sql`
- `psql <fresh local URL> -X -v ON_ERROR_STOP=1 -f` each of the five
  `phase1-*.sql` security suites.
- `$env:PHASE1_SECURITY_DATABASE_NAME=<isolated database>; npm.cmd run test:postgres`
- `npm.cmd test`, `npm.cmd run lint`, `npm.cmd run typecheck`,
  `npm.cmd run build`, `npm.cmd audit`, `npm.cmd audit --omit=dev`

No secrets were added, no production connection was used, and no deployment
was performed.

## Reports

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
- [PHASE2_IMPLEMENTATION_REPORT.md](./PHASE2_IMPLEMENTATION_REPORT.md)
- [PHASE2_DATABASE_REPORT.md](./PHASE2_DATABASE_REPORT.md)
- [PHASE2_TEST_REPORT.md](./PHASE2_TEST_REPORT.md)
- [PHASE2_READINESS_REPORT.md](./PHASE2_READINESS_REPORT.md)
- [PRODUCTION_READINESS_CHECKLIST.md](./PRODUCTION_READINESS_CHECKLIST.md)
- [KEY_MANAGEMENT_RUNBOOK.md](./KEY_MANAGEMENT_RUNBOOK.md)
