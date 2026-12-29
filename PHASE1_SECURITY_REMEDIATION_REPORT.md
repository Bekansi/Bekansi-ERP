# Phase 1 Security Remediation Report

**Status: Remediation implemented and locally verified; Phase 1 is NOT ACCEPTED.**
**Phase 2: IN PROGRESS (separate warehouse master-data API slice). Production actions: NONE.**

## Remediation summary

The prior implementation trusted caller-controlled `request.jwt.claims`,
lacked branch memberships and a protected API, granted broad runtime DML, and
had no generic approval/idempotency controls or automatic audit generation.
Migrations 001-009 were preserved. New migrations 010-015 add:

1. A private HMAC-signed, short-lived database context and subject-to-active-
   user lookup; branch memberships and branch RLS; restricted runtime grants.
2. Transaction-coupled audit triggers with actor, tenant, branch, request,
   transaction, and database-principal metadata.
3. Generic maker-checker approval state and transaction-scoped idempotency
   operations with duplicate-key, request-hash, rollback, and concurrency
   handling.
4. A correction for PostgreSQL `pgcrypto.hmac` requiring bytea input.
5. Tenant identity on role-permission assignments, a composite tenant-safe
   foreign key, and cascade-safe row-based audit attribution.

The application now has a server-only JWT verifier, transaction-bound DAL,
and protected `GET /api/v1/session` Route Handler. It validates an external
JWKS signature (or server-only HS256 secret), issuer, audience, role, expiry,
UUID subject, tenant membership, and branch membership. The user’s requested
tenant and branch are treated only as selectors.

## Requirements and outcomes

| Requirement | Status | Evidence / limit |
|---|---|---|
| Preserve migrations 001-009 and existing workspace | PASS | New ordered migrations 010-015; no project recreation |
| Real PostgreSQL 17 migration compatibility | PASS | Fresh local DB applied 001-015; existing local databases advanced |
| Migration order, SHA-256 journal and clean rerun | PASS | 15 journal rows matched; rerun skipped all; controlled checksum tamper was rejected and restored |
| Migration failure recovery | PASS | Deliberate temporary failure rolled back both schema and journal changes |
| Signed identity and caller-controlled claim spoofing | PASS (local) | Direct PG tests: unsigned GUC, altered claim, bad signature, expired context and subject/tenant mismatch fail closed |
| Tenant A/B SELECT/INSERT/UPDATE/DELETE isolation | PASS (tested cases) | Direct PostgreSQL roles and restricted `bekansi_app`; foreign row reads/mutations denied |
| Same-tenant branch membership | PASS (tested cases) | Tenant A users with different branch memberships; API/DAL denies non-member branch |
| RBAC/self-grant and branch privilege enforcement | PASS (tested cases) | Role, user-role, branch-membership and permission attempts tested under PostgreSQL |
| Platform administration separate from approval | PASS (tested fixture) | `platform.tenant.manage` does not imply `approval.decide` |
| Protected API/JWT verification | PASS (local fixture) | Live Route Handler exercised with locally generated ES256/JWKS tokens and PostgreSQL |
| Automatic audit, actor/tenant/request/transaction metadata | PASS (tested writes) | Company INSERT/UPDATE/DELETE produce committed event rows and valid chain; rollback removes data and events |
| Audit mutation controls | PASS (tested cases) | Tenant RLS, append-only trigger and table-owner mutation probes |
| Role-permission cascade audit | PASS | Migration 015; role delete succeeds and permission assignment INSERT/DELETE audit chain verifies |
| Generic maker-checker | PASS (primitive) | Same-user approval rejected; separate approver; branch scope; consume rollback and duplicate consume rejection |
| Generic idempotency | PASS (primitive) | Same key/hash replay; mismatch rejected; rollback and concurrent duplicate claims verified |
| Actual financial/inventory/order/sales approval and duplicate posting | NOT VERIFIED | These posting domains/routes do not exist; generic primitives are not yet integrated |
| Live Supabase/provider integration | NOT VERIFIED | No provider URL or credentials configured; local cryptographic test only |
| Runtime signing-key provisioning in app databases | NOT VERIFIED | A test-only key is used only in disposable fixtures; no runtime secret was provisioned |
| ESLint, TypeScript, unit tests, production build | PASS | Details in application report |
| Production security posture / no critical vulnerability | NOT VERIFIED | No production configuration/service was tested; local PostgreSQL trust auth and admin bypass remain |
| Phase 2 | IN PROGRESS | Only the branch-scoped warehouse master-data API is implemented; no Phase 2 acceptance claimed |

## Root-cause correction

The first live PostgreSQL test run exposed that migration 010 called
`public.hmac(text, bytea, text)`, an unavailable PostgreSQL overload. The
database rejected the function call during identity resolution. Rather than
editing an applied migration, migration 014 replaces the verifier and passes
`convert_to(payload, 'UTF8')` as bytea. Fresh initialization and integration
tests then passed.

The role-cascade regression then found that audit tenant lookup depended on a
parent role already deleted by the FK cascade. Migration 015 stores the tenant
ID on `role_permissions`, replaces the single-column role FK with a composite
same-tenant FK, and takes the audit tenant from the affected row. The focused
regression and full PostgreSQL integration suite now pass.

## Local test evidence

- PostgreSQL 17.12 on `127.0.0.1:55432`.
- Four isolated fresh local databases are verified with migrations 001-017;
  the latest was initialized directly from all 17 files.
- The repository runner skipped all 17 on rerun after checksum verification.
- A disposable journal hash was altered; the runner rejected migration 014
  with `Migration checksum mismatch`; the exact recorded hash was restored and
  rerun then skipped all 15.
- Direct PostgreSQL SQL suites: fixture loader plus tenant isolation, RBAC,
  claim-boundary, owner append-only, and 30-event audit-order tests all
  completed successfully.
- `npm.cmd run test:postgres`: 4 passed, 0 failed, 0 skipped against real local
  PostgreSQL and a local ES256 JWKS fixture; includes role-cascade and
  warehouse API audit/security cases.
- `npm.cmd test`: 18 passed, 0 failed, 4 PostgreSQL integration cases skipped
  unless explicitly enabled.
- ESLint, TypeScript, production build, local homepage HTTP 200, and
  unconfigured-auth API fail-closed HTTP 503 passed.

No secret values, production connections, external provider calls, deployments,
or real business records were used. Migrations 016-017 are the separate Phase 2
warehouse slice; they do not resolve the outstanding Phase 1 business-posting
or operational acceptance requirements.

## Residual security and acceptance limits

- The local PostgreSQL `pg_hba.conf` trusts loopback connections for all roles.
  The server is loopback-only, but any local process can authenticate as the
  local `postgres` administrator. This task did not alter machine-level
  configuration. Do not reuse this for shared or production environments.
- PostgreSQL owners/superusers can bypass RLS and disable/replace triggers.
  Privileged bootstrap events are recorded with database-principal metadata,
  but a privileged administrator can still alter the audit system itself.
- SQL signature comparison is PostgreSQL text equality, not a separately
  verified constant-time primitive.
- HMAC key rotation, backup/restore, immutable external audit export, and
  operational secret rotation were not configured or tested.
- Supabase is absent from the environment, and production auth/provider
  readiness is unverified. The test HMAC key is only a deterministic fixture.
- Approval and idempotency are safe reusable database primitives, not proof
  against duplicate financial posting until every posting path uses them in
  the same transaction.
- No payment, accounting, stock, purchase, order, sales, or journal posting
  module exists in this workspace; no thresholds or business policies were
  invented.

## Acceptance decision

**Phase 1 is NOT ACCEPTED for owner sign-off.** The local foundation
remediation is implemented and tested, but live provider configuration,
runtime key provisioning, operational hardening, and integration of the
generic transaction controls with future business posting flows remain
unverified. Do not begin Phase 2 until the owner reviews these limits and
authorizes the next work.
