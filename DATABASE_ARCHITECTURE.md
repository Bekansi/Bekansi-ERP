# BEKANSI FURNITURE ERP - Database Architecture

## Database Strategy

PostgreSQL is the authoritative database. PostgreSQL UUIDs, foreign keys,
check constraints, unique constraints, indexes, transactions, RLS, and triggers
enforce structural integrity. Migrations are ordered and checksum-controlled.

## Domain Groups

1. Tenancy and organizations.
2. Branches and warehouses.
3. Users and access control.
4. Products and engineering.
5. Materials and units.
6. BOM and routing.
7. Suppliers and procurement.
8. Inventory.
9. Production and costing.
10. Quality.
11. Customers and CRM.
12. Quotations and sales.
13. Projects.
14. Delivery and service.
15. Human resources.
16. Accounting and finance.
17. Approvals and audit.
18. Documents.
19. AI and reporting configuration.

## Tenant Isolation

Tenant-owned tables contain an explicit `tenant_id`. RLS uses a database-
verified, short-lived HMAC context generated only after server-side JWT
verification. Composite foreign keys prevent matching across tenants where
relationships can be assigned to a user or branch. Branch visibility is based
on `user_branch_access`; requested tenant/branch IDs are selectors only.

## Current Migration State

- `001_core_tenancy.sql`: tenants, companies, branches, RLS.
- `002_identity_and_rbac.sql`: roles, permissions, users, assignments.
- `003_governance_and_audit.sql`: append-only audit and hash chain.
- `004-009`: permission-aware RLS, self-grant protection, actor binding,
  serialized audit ordering, and tenant-scoped verification.
- `010`: signed tenant context, branch membership, and runtime least privilege.
- `011`: transaction-coupled audit for existing tenant core/access tables.
- `012`: generic maker-checker approval and idempotency primitives.
- `013`: database principal metadata for privileged bootstrap writes.
- `014`: PostgreSQL bytea/text HMAC argument correction.
- `015`: tenant-keyed role-permission assignments and cascade-safe audit
  attribution.
- `016`: branch-scoped warehouse master data, RLS, audit trigger, and guarded
  list/create functions.
- `017`: unambiguous warehouse function variable scoping, retained as a new
  migration rather than editing applied migration 016.

Migrations 001-017 were applied and checksum-verified on local PostgreSQL
17.12. Migration 016-017 add master data only; stock movement and
approval/idempotency primitives are not yet wired to financial, inventory,
order, or sales posting modules.
