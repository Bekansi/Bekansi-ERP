# Phase 1 Verification Report

**Decision: NOT ACCEPTED for owner sign-off. Phase 2: IN PROGRESS.**
**Local remediation outcome: PASS with documented limitations.**

No production connection, deployment, external integration, or real business
data access occurred.

## Acceptance matrix

| Requirement | Status | Evidence |
|---|---|---|
| PostgreSQL installation/version/readiness | PASS | PostgreSQL 17.12, `127.0.0.1:55432`, accepting connections |
| Migration syntax/schema/order | PASS | Phase 1 migrations 001-015 plus Phase 2 migrations 016-017 applied on PostgreSQL 17.12 |
| SHA-256 checksums / mismatch handling | PASS | 17 journal checksums matched; controlled 014 mismatch rejected and restored |
| Clean initialization | PASS | Fresh database initialized from migrations 001-017 |
| Migration rerun | PASS | All 17 skipped on matching hashes |
| Migration failure recovery | PASS | Deliberate failing probe rolled back its table and journal record |
| Foreign keys / unique constraints / indexes / functions / triggers | PASS | Catalog and migration execution verified |
| RLS activation | PASS | 14 public tables RLS-enabled; 0 FORCE RLS |
| Tenant A/B SELECT isolation | PASS | Direct PostgreSQL cases |
| Cross-tenant INSERT/UPDATE/DELETE | PASS | INSERT rejected; UPDATE/DELETE affected 0 rows |
| Manipulated tenant, role, branch identifiers | PASS | Direct PostgreSQL signed-context and RLS cases |
| Same-tenant branch access | PASS | Distinct branch memberships tested through API/DAL and SQL |
| Caller-controlled claim GUC | PASS (rejected) | Unsigned, altered, expired, wrong-signature and wrong-tenant contexts fail closed |
| RBAC self-escalation / branch grants / role revocation | PASS | Direct role and policy tests |
| Platform admin separation from approval | PASS | Platform tenant-management permission lacks approval authority |
| JWT provider integration | NOT VERIFIED | Local ES256/JWKS fixture passed; Supabase is not configured |
| Protected API authz | PASS (local) | Route Handler tested against real local PostgreSQL |
| Audit event creation/actor/tenant/branch/request/transaction | PASS (tested writes) | Company and approval writes are trigger-audited |
| Audit update/delete and chain integrity | PASS (tested cases) | Tenant RLS, append-only owner probes, verifier |
| Role-permission cascade audit | PASS | Role deletion succeeds; child INSERT/DELETE events and audit chain verified |
| Warehouse API tenant/branch/RBAC | PASS (local) | `GET`/`POST` tested through real PostgreSQL; unauthorized user/branch, duplicates, malformed payload, and direct table access rejected |
| Maker-checker | PASS (generic primitive) | Self-approval rejected, independent approver, branch check, consume-once |
| Idempotency | PASS (generic primitive) | Rollback, replay, mismatch, concurrent duplicate claim cases |
| Business posting enforcement | NOT VERIFIED | No business posting modules exist to integrate with primitives |
| ESLint / TypeScript / production build | PASS | All completed successfully |
| Local app startup / homepage | PASS | Production build started on ephemeral loopback port; homepage HTTP 200 |
| Auth with missing configuration | PASS (fail closed) | Protected API returned HTTP 503 |
| Critical production vulnerabilities | NOT VERIFIED | Production systems/configuration were not accessed |
| Phase 2 implementation | IN PROGRESS | Only branch-scoped warehouse master-data API is implemented; no UI or other Phase 2 modules |

## Commands executed

- `C:\PG17V2\pgsql\bin\pg_isready.exe -h 127.0.0.1 -p 55432`
- `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\run-migrations.ps1 -DatabaseUrl <loopback database URL>`
- `psql <loopback database URL> -X -v ON_ERROR_STOP=1 -f .\database\tests\phase1-fixtures.sql`
- `psql <loopback database URL> -X -v ON_ERROR_STOP=1 -f` each of
  `phase1-tenancy-security.sql`, `phase1-rbac.sql`,
  `phase1-claim-trust-boundary.sql`, `phase1-audit-owner.sql`, and
  `phase1-audit-order.sql`.
- `PHASE1_SECURITY_DATABASE_NAME=<isolated test database> npm.cmd run test:postgres`
  — 4 passed on a fresh database with migrations 001-017, including role
  cascade and warehouse API coverage.
- A temporary migration failure probe returned nonzero and left neither its
  table nor a journal row; the probe file was removed afterward.
- `npm.cmd test` — 18 passed, 4 intentionally skipped without explicit DB
  integration setup.
- `npm.cmd run lint`, `npm.cmd run typecheck`, `npm.cmd run build` — passed.
- Local production start on OS-assigned ephemeral loopback port — homepage
  HTTP 200; protected API without provider config HTTP 503. The first fixed
  port was OS-denied; the ephemeral-port retry succeeded and was stopped.

## Evidence and corrective action

The first PostgreSQL runtime test exposed a real defect in migration 010:
`pgcrypto.hmac` did not accept the supplied text/bytea argument types. Migration
014 corrects the payload to UTF-8 bytea without rewriting an applied file.
Afterward, clean initialization, all integration suites, checksum rerun, and
checksum-mismatch rejection passed.

A later regression test found that deleting a role with permission assignments
failed because the audit trigger queried the parent role after the cascade had
removed it. Migration 015 stores `tenant_id` on `role_permissions`, adds a
composite same-tenant foreign key, and derives audit scope from the row itself.
The regression verifies role deletion, child audit events, and the chain.

The Phase 2 warehouse API's first test run found ambiguous PL/pgSQL tenant and
branch variable names in migration 016. Migration 017 corrects the function
scope without editing 016. The final clean database and full PostgreSQL
integration run pass.

## Outstanding owner review items

- Local PostgreSQL `pg_hba.conf` uses `trust` for loopback. No workstation
  configuration was changed. Do not use this on a shared or production host.
- Live Supabase/JWKS configuration and runtime HMAC key provisioning are absent;
  app APIs remain unavailable until the owner provisions approved settings.
- Privileged database owners/superusers can bypass RLS and disable triggers.
- Generic approval/idempotency primitives are not yet used by business posting
  operations; do not infer financial or inventory safety from primitive tests.
- No financial or business-posting code was begun. Phase 2 is limited to the
  tested warehouse master-data API; the rest of the Phase 2 scope is outstanding.
