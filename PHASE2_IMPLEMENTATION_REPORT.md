# Phase 2 Implementation Report

**Status: IN PROGRESS. Phase 1 owner acceptance remains PENDING.**

## Authorization and scope

The current assignment explicitly authorized Phase 2 to begin while Phase 1
operational verification remains open. The repository roadmap previously had no
Phase 2 modules defined. This first increment follows the assignment's
organization/warehouse foundation without relaxing existing tenant or branch
controls.

## Implemented

### Branch-scoped warehouse master-data API

- `GET /api/v1/warehouses` lists rows for the signed-in user's selected,
  authorized branch.
- `POST /api/v1/warehouses` creates a warehouse in that branch and requires the
  `warehouse.manage` RBAC permission.
- Auth uses the shared server-side bearer/JWT and tenant-scope resolver.
- The database function rechecks signed tenant identity, user identity,
  selected branch membership, and permission.
- Tenant/branch composite foreign keys, branch-local unique code, RLS policies,
  restricted table privileges, and audit triggers are database-enforced.
- The restricted app role can execute the guarded functions but has no direct
  warehouse table SELECT or INSERT privilege.
- Request validation rejects unknown fields, invalid codes/names, malformed
  JSON, missing branch scope, duplicate codes, and unauthorized operations.
- Errors do not return database messages or credentials; logs include only
  safe error metadata.

### Migrations

- `016_warehouse_master_data.sql` adds the permission, warehouse table, RLS,
  audit trigger, and guarded functions.
- Its first PostgreSQL API test exposed ambiguous tenant/branch PL/pgSQL
  variables. `017_warehouse_function_scope.sql` fixes the functions without
  editing the applied migration.

## Not implemented

No warehouse browser UI, warehouse locations, editing/deactivation endpoint,
stock balances/movements, reservation/transfer/adjustment workflows, branches
or departments UI, employees, customers, suppliers, product catalog, units,
accounting setup, tax rules, public pricing, or production integrations.
Generic approvals/idempotency are not connected to business posting.

The API is functional only when an approved auth provider and runtime signing
key are configured. Local tests used a loopback JWKS fixture and test-only
PostgreSQL key; no live provider was used.

## Validation

See [PHASE2_TEST_REPORT.md](./PHASE2_TEST_REPORT.md) and
[PHASE2_DATABASE_REPORT.md](./PHASE2_DATABASE_REPORT.md). No deployment or
production access occurred.
