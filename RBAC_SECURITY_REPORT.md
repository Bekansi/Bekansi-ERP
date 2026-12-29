# RBAC Security Report

**Status: PASS for the tested local database policies and approval primitives.**
Production authorization configuration is NOT VERIFIED.

## Database RBAC results

| Requirement | Status | Evidence |
|---|---|---|
| Permitted role creation | PASS | Tenant A administrator can create tenant roles |
| Ordinary-user role creation | PASS | Rejected by RLS/permission policy |
| User-role assignment across tenants | PASS | Tenant and composite-key checks prevent mismatched assignment |
| Self-assignment / privilege escalation | PASS | Ordinary user and tenant admin cannot assign a privileged role to self |
| Self-elevation of an assigned role's permissions | PASS | Rejected |
| Unauthorized branch membership grant | PASS | Ordinary user cannot grant itself access to another branch |
| Authorized branch membership checks | PASS | Branch membership is explicit and tenant-consistent |
| Role revocation | PASS | Authorized admin removed another user's role inside a rollback-only test |
| Role deletion with permission assignments | PASS | Composite same-tenant FK cascades; child DELETE is audited without parent lookup |
| Platform tenant-management vs approval | PASS | `platform.tenant.manage` does not grant `approval.decide` |
| Protected API server-side tenant/branch auth | PASS (local) | Session and warehouse Route Handler tests use real PostgreSQL |
| Warehouse creation permission | PASS (local) | `warehouse.manage` is checked in both the API transaction and guarded DB function |
| Warehouse direct table privileges | PASS (denied) | `bekansi_app` has no direct warehouse SELECT/INSERT; only guarded functions are executable |
| Maker-checker | PASS (generic primitive) | Same maker cannot decide its own request; independent approver required |
| Approval branch scoping | PASS (tested) | Approver needs membership in the request branch |
| Approval consume-once | PASS (tested) | Only submitting user can consume; repeat consumption is rejected |
| Financial approval thresholds / accounting policy | NOT VERIFIED | No finance posting model or policy exists |

## Runtime privilege boundary

`bekansi_app` inherits `bekansi_runtime`, a `NOLOGIN` role without superuser,
`CREATEDB`, `CREATEROLE`, or `BYPASSRLS`. On the tested database, the runtime
role has no direct `SELECT`/`INSERT`/`UPDATE` privilege on `companies` and no
direct update privilege on `user_roles`. The protected session endpoint uses
signed context helpers; generic approval/idempotency actions are exposed by
security-definer functions with explicit permission checks.

## Test evidence

- `phase1-fixtures.sql` seeded two tenants, three users, three role profiles,
  permissions, and separate branch memberships.
- `phase1-rbac.sql` passed ordinary-user restrictions, self-grant/elevation
  rejection, unauthorized branch grant rejection, and authorized role
  revocation.
- The direct PostgreSQL integration regression created and deleted a disposable
  role with an assigned permission; both assignment audit events were present
  and the tenant audit chain verified.
- The warehouse API integration test created/listed a warehouse under
  `warehouse.manage`; an ordinary branch user was denied, and the runtime role
  could not query the table directly.
- `test:postgres` passed four tests including direct PostgreSQL privilege,
  API, branch, maker-checker, rollback, and idempotency cases.

Commands:

```powershell
psql <fresh local URL> -X -v ON_ERROR_STOP=1 -f .\database\tests\phase1-fixtures.sql
psql <fresh local URL> -X -v ON_ERROR_STOP=1 -f .\database\tests\phase1-rbac.sql
$env:PHASE1_SECURITY_DATABASE_NAME = '<isolated database>'
npm.cmd run test:postgres
```

## Limitations

- Test-only SQL roles are `NOLOGIN` and exercised with `SET ROLE`; the API
  integration separately used the restricted `bekansi_app` login.
- No live Supabase identity, platform operator, or production API configuration
  was tested.
- The permission catalog allows policy composition, but no real financial
  posting/approval workflows exist. The generic primitives are not yet wired to
  business operations.
- Database owners/superusers can bypass RLS; their credentials and local trust
  authentication remain operational risks.
