# Phase 2 Readiness Report

**Status: NOT READY for Phase 2 acceptance; implementation is IN PROGRESS.**
**Phase 1 owner acceptance: PENDING.**

## Gate

| Criterion | Status | Evidence / reason |
|---|---|---|
| Phase 1 local PostgreSQL baseline | PASS (local) | Migrations 001-017 applied and checksum-verified on PostgreSQL 17.12 |
| Tenant RLS, signed identity, and branch scope | PASS (tested locally) | Cross-tenant/unsigned/expired/wrong-signature tests passed |
| RBAC/self-grant/role revocation | PASS (tested locally) | Direct PostgreSQL policies and privilege tests passed |
| Protected session and warehouse APIs | PASS (local fixture) | Local JWKS tokens, selected branch membership, warehouse role enforcement tested against real PostgreSQL |
| Warehouse master-data API | PASS (limited slice) | Branch-scoped list/create, uniqueness, audit, and direct table privilege denial |
| Organization and warehouse module | IN PROGRESS | No browser UI, warehouse location hierarchy, edit/deactivate controls, or branch administration UI |
| Customers, suppliers, workforce, products, units | NOT STARTED | No implemented modules |
| Inventory ledger and transfers | NOT STARTED | No stock balances, movements, reservations, or transfer workflows |
| Financial master data and posting | NOT STARTED | No chart of accounts or posting route; no accounting/tax treatment invented |
| Maker-checker / idempotency posting integration | NOT VERIFIED | Generic primitives are not integrated with business posting workflows |
| Provider/key operations | NOT VERIFIED | No live provider/JWKS or application signing key configured |
| Production security/deployment | NOT VERIFIED | Production systems were not accessed or deployed |
| Application unit/lint/type/build | PASS | 18 tests passed; 4 DB tests skipped by default and run separately; lint, typecheck, build passed |
| Phase 1 owner acceptance | PENDING | Operational, provider/key, and business-posting blockers remain |

## Implemented Phase 2 scope

Only the branch-scoped warehouse master-data API is currently implemented:

- `GET /api/v1/warehouses` returns rows for the selected authorized branch.
- `POST /api/v1/warehouses` requires `warehouse.manage`.
- PostgreSQL enforces tenant/branch FKs, branch-local code uniqueness, RLS,
  guarded security-definer functions, and audit triggers.
- The runtime app role has no direct warehouse-table privileges.

The endpoint was exercised through local ES256/JWKS tokens and real PostgreSQL.
This is not a full warehouse UI or an inventory module.

## Blocking items

1. Owner must provide approved auth-provider/JWKS configuration and define
   runtime HMAC key provisioning, rotation, and revocation. Test-only values
   must not be used outside disposable local tests.
2. Harden local PostgreSQL `trust` authentication before any shared use; decide
   operational controls for owner/superuser access, backups, audit export, and
   monitoring.
3. Complete the organization UI and other Phase 2 modules in dependency order,
   retaining server-side authorization and database enforcement.
4. Before financial postings, obtain accountant/owner-approved accounting,
   tax, approval, period, and reversal policies. Do not invent opening balances
   or statutory settings.
5. Test deployment and production TLS, secret storage, recovery, rate limiting,
   logging, dependency posture, and live provider behavior only in an
   owner-authorized environment.

No deployment or production access occurred. Phase 2 must not be considered
complete based on the warehouse API slice.
