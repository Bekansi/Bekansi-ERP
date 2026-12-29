# Tenant Isolation Test Report

**Status: PASS for the tested local PostgreSQL/API cases.**
Production identity/provider integration remains NOT VERIFIED.

## Test setup

- PostgreSQL 17.12, fresh isolated local database, deterministic test fixtures.
- Two tenants with separate users, roles, companies, and branches.
- Tenant A has two branches: its administrator is explicitly assigned both;
  its ordinary user is assigned only Branch A2.
- Tenant B has its own branch and user.
- SQL policy tests use `NOLOGIN` roles and signed contexts produced by the
  local test administrator. Application tests use the restricted
  `bekansi_app` login role and an application-generated HMAC context.
- API tests use locally generated ES256 bearer tokens and a loopback JWKS
  fixture. No external auth provider is contacted.

## Results

| Scenario | Status | Result |
|---|---|---|
| Tenant A and B SELECT isolation | PASS | Each tenant sees its own company/branch data only |
| Cross-tenant company INSERT | PASS | RLS rejects it |
| Cross-tenant company UPDATE/DELETE | PASS | Zero foreign rows affected |
| Manipulated foreign tenant/branch IDs | PASS | Foreign tenant membership and unauthorized branch selectors rejected |
| Branch A user access to Branch A1 without membership | PASS | Direct SQL/API returns no branch data or HTTP 403 |
| Branch A2 membership | PASS | Authorized ordinary user can access Branch A2 |
| Warehouse list branch scoping | PASS | A user assigned to both branches sees only the selected branch's warehouse rows |
| Warehouse create authorization | PASS | `warehouse.manage` permission and current-branch membership are required |
| Warehouse cross-tenant / cross-branch scope | PASS | Tenant/branch mismatch is rejected before the guarded database function |
| Warehouse direct table access | PASS (denied) | Restricted application role has no direct SELECT/INSERT grants; it can call only the guarded functions |
| Warehouse duplicate code / malformed payload | PASS | Duplicate branch code returns HTTP 409; invalid shape returns HTTP 400 |
| Unsigned `request.jwt.claims` spoof | PASS | No tenant identity is resolved |
| Changed unsigned claims after valid signed context | PASS | Verified tenant remains unchanged |
| Invalid HMAC signature | PASS | Identity resolves to NULL |
| Expired signed context | PASS | Identity resolves to NULL |
| Valid signature with another tenant selector | PASS | Active subject/tenant mapping rejects it |
| API missing bearer token | PASS | HTTP 401 |
| API invalid JWT | PASS | HTTP 401 |
| API malformed tenant/branch selector | PASS | HTTP 400 |
| API valid JWT and member branch | PASS | HTTP 200 with resolved user/tenant/branch |
| API valid JWT and non-member branch | PASS | HTTP 403 |
| API with auth provider not configured | PASS (fail closed) | HTTP 503 |
| Runtime direct business-table write | PASS (denied) | Restricted app role has no direct table write/select grants on companies or warehouses |

## Executed commands

- `psql <fresh local URL> -X -v ON_ERROR_STOP=1 -f .\database\tests\phase1-fixtures.sql`
- `psql <fresh local URL> -X -v ON_ERROR_STOP=1 -f .\database\tests\phase1-tenancy-security.sql`
- `psql <fresh local URL> -X -v ON_ERROR_STOP=1 -f .\database\tests\phase1-claim-trust-boundary.sql`
- `PHASE1_SECURITY_DATABASE_NAME=<isolated database> npm.cmd run test:postgres`

The direct SQL tenant suite and claim-boundary suite completed without errors.
`test:postgres` passed all 4 tests on a clean migration-001-to-017 database,
including the session and warehouse Route Handlers against real local
PostgreSQL.

## Important limitations

- The HMAC secret used by fixtures is deterministic and test-only. It is not
  provisioned in the local application databases for interactive use.
- Supabase is not configured. Local JWKS testing proves JWT verification
  mechanics, not live provider integration or production configuration.
- PostgreSQL owners/superusers can bypass RLS. The app role is restricted, but
  this does not defend against compromised workstation/admin credentials.
- The only Phase 2 API is warehouse master data. Sales, purchasing, stock
  movements, financial postings, and their tenant/branch isolation are not
  implemented or verified.
