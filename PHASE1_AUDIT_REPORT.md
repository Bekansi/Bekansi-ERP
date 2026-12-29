# Phase 1 Audit Report

**Result: LOCAL SECURITY REMEDIATION VERIFIED; PHASE 1 NOT ACCEPTED.**
**Phase 2: IN PROGRESS (limited warehouse master-data API).**

## What was verified

- PostgreSQL 17.12 migrations 001-017 applied to the existing local development
  databases and to four isolated fresh databases.
- SHA-256 journal comparisons, idempotent rerun, and deliberate checksum
  mismatch rejection/restoration.
- Signed tenant context, active user-to-tenant mapping, branch membership,
  caller-controlled GUC spoof resistance, and least-privilege app role.
- Tenant A/B isolation and same-tenant branch separation using direct
  PostgreSQL sessions; a protected Next.js Route Handler was exercised against
  real local PostgreSQL with local ES256/JWKS tokens.
- Transaction-coupled audit rows for company and approval writes, rollback
  behavior, hash-chain verification, append-only mutation probes, and
  privileged-principal metadata.
- A new branch-scoped warehouse create/list API was tested with local JWT/JWKS
  fixture tokens; direct table access is denied and inserts are audited.
- Cascade deletion of a role with permission assignments commits and emits
  both assignment INSERT and DELETE audit events; the tenant chain verifies.
- Generic independent approval and idempotency primitives, including same-user
  approval rejection, branch scope, rollback, replay, hash mismatch, and
  concurrent duplicate claims.
- Node tests, ESLint, TypeScript, production build, production homepage, and
  fail-closed API response with absent auth configuration.

## Final status matrix

| Area | Status | Notes |
|---|---|---|
| Real PostgreSQL syntax / schema / constraints / indexes / RLS | PASS | PostgreSQL 17.12; catalog inventory in migration report |
| Migration checksums / order / clean init / rerun | PASS | Migrations 001-017; Phase 2 migrations 016-017 are additive |
| Tenant SELECT/INSERT/UPDATE/DELETE and manipulated identifiers | PASS | Tested directly under tenant roles |
| Same-tenant branch access | PASS | Tenant A users have different explicit branch memberships |
| RBAC/self-grant/role revocation | PASS | Role assignment, branch access, and revocation tests |
| Platform tenant admin vs approval authority | PASS | Platform permission is separate from `approval.decide` |
| JWT and API boundary | PASS (local fixture) | Live provider integration remains not verified |
| Audit generation / actor / tenant / state / transaction | PASS (tested core writes) | Not wired to absent financial/business posting modules |
| Audit append-only and chain integrity | PASS (tested cases) | Owner/superuser can still bypass/replace controls |
| Generic maker-checker / idempotency | PASS (primitive) | Actual post operations are not present or protected yet |
| Production auth, key operations, provider integration | NOT VERIFIED | No provider or production configuration accessed |
| Phase 1 acceptance | NOT ACCEPTED | Owner review and the items below remain |
| Phase 2 | IN PROGRESS | Only warehouse master-data API; no finance, stock ledger, or UI |

## Known issues and residual risks

1. Local PostgreSQL grants `trust` authentication on loopback. Any local process
   can connect as `postgres`; this is not appropriate for a shared machine.
   Configuration was inspected but not changed.
2. PostgreSQL owners/superusers can bypass RLS or disable triggers. Audit
   events record database-principal metadata, but cannot protect against a
   compromised superuser controlling the audit system.
3. Supabase is not configured. JWT verification was tested with a local JWKS
   server; no real provider integration was attempted.
4. No HMAC secret was provisioned for application use in `bekansi_dev` or
   `bekansi_dev_clean`; the deterministic key is test-only. The protected API
   correctly returns 503 when auth is not configured.
5. Generic approval/idempotency are database primitives only. No accounting,
   finance, inventory, order, purchase, or sales posting path exists to prove
   end-to-end business duplicate/approval prevention.
6. The database HMAC comparison is not separately proven constant-time, and
   key rotation, immutable external audit export, backup/restore, and load
   testing remain unverified.

## Test evidence summary

- Direct SQL test fixture and five PostgreSQL suites: completed successfully.
- `015_role_permission_tenant_audit.sql` fixes a cascade failure by keeping
  tenant identity on the child row and deriving audit attribution from it.
- Migrations 016-017 add the warehouse data/API slice; migration 017 corrects
  the initial ambiguous tenant/branch variable references found by integration
  testing.
- `npm.cmd run test:postgres`: 4 passed, 0 failed, 0 skipped.
- `npm.cmd test`: 18 passed, 0 failed, 4 skipped by default (explicit DB
  integration command enables them).
- `npm.cmd run lint`, `npm.cmd run typecheck`, `npm.cmd run build`: passed.
- Local production homepage: HTTP 200; unconfigured protected API: HTTP 503.

No secret values, production connections, external integrations, deployments,
or real business data were used.

**Decision:** The remediation is verified within the local scope; owner
acceptance is still required. The current assignment authorizes limited Phase 2
implementation, but unresolved security controls remain enforced and no
production use is authorized.
