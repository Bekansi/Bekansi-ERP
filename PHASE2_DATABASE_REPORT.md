# Phase 2 Database Report

**Status: PASS for the warehouse master-data schema on local PostgreSQL 17.12.**

## Migration evidence

Migrations 016-017 were applied transactionally after 001-015 on an empty
local database. The migration runner then skipped all 17 matching checksums.
Both existing local development databases and prior isolated verification
databases were advanced through 017. No applied migration was rewritten.

| Migration | Purpose | SHA-256 |
|---|---|---|
| `016_warehouse_master_data.sql` | Warehouse table, tenant/branch relationships, permission, RLS, audit trigger, and guarded functions | `9b60ae7929d79fc289c7626a86444932d602064c98d38c8f69e207a61027f28c` |
| `017_warehouse_function_scope.sql` | Fix ambiguous PL/pgSQL scope found by the first real API test | `6dd51031f36ea1f6080541ae3a474a1afbe48c5654b6f03964f08a57f6ec7b16` |

## Warehouse schema

`public.warehouses` includes UUID identity, tenant ID, required branch ID,
uppercase warehouse code, name, active flag, creator, and creation timestamp.

Constraints:

- `(branch_id, tenant_id)` references a branch in the same tenant.
- `(created_by, tenant_id)` references a user in the same tenant.
- `(tenant_id, branch_id, code)` is unique.
- Code and name have database-level validation.

Authorization and audit:

- RLS is enabled. Reads require tenant identity and branch membership; writes
  require the selected branch and `warehouse.manage`.
- `list_branch_warehouses()` returns only the selected branch.
- `create_warehouse(text, text)` rechecks identity, branch membership, and
  permission before inserting.
- Inserts invoke the shared transactional audit trigger.
- `PUBLIC`, `bekansi_runtime`, and `bekansi_app` have no direct table grants.
  `bekansi_runtime` receives EXECUTE only on the guarded functions.

## Fresh schema inventory

On `bekansi_phase1_remediation_verify_phase2_20261229` after migration 017:

| Catalog item | Count |
|---|---:|
| Public tables including migration journal | 15 |
| Constraints | 83 |
| Indexes | 42 |
| RLS policies | 39 |
| RLS-enabled public tables | 14 |
| `FORCE ROW LEVEL SECURITY` tables | 0 |

Both `bekansi_app` and `bekansi_runtime` have `NOSUPERUSER`, `NOCREATEDB`,
`NOCREATEROLE`, and `NOBYPASSRLS`. The app role has no direct warehouse SELECT
or INSERT privilege and has EXECUTE on the guarded creation function.

## Limits

PostgreSQL owners/superusers can still bypass RLS or alter functions/triggers.
This additive schema is not a stock ledger and has no balance, movement,
transfer, reservation, valuation, or financial posting tables.
