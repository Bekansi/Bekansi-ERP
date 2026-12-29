# Phase 2 Test Report

**Status: PASS for the implemented warehouse API slice. Phase 2 overall remains IN PROGRESS.**

## Direct PostgreSQL integration

Command:

```powershell
$env:PHASE1_SECURITY_DATABASE_NAME = 'bekansi_phase1_remediation_verify_phase2_20261229'
npm.cmd run test:postgres
```

Final result on a fresh PostgreSQL 17.12 database with migrations 001-017:

- Tests: 4
- Passed: 4
- Failed: 0
- Skipped: 0

Warehouse cases exercised through the protected Route Handler include:

- Missing bearer token and missing branch scope.
- Authorized warehouse create/list.
- Branch selection prevents an authorized multi-branch user from seeing rows
  outside the selected branch.
- Ordinary branch user without `warehouse.manage` is denied.
- Cross-tenant/branch selector is denied.
- Duplicate branch-local code returns HTTP 409.
- Invalid payload returns HTTP 400.
- Direct runtime table access is denied.
- Warehouse audit actor, tenant, branch, and hash chain are verified.

The first run failed with PostgreSQL SQLSTATE `42702` from ambiguous
tenant/branch PL/pgSQL variables in migration 016. Migration 017 corrected the
function scope without rewriting 016. The final clean-init and repeat
integration run passed.

## Regression and build checks

| Check | Result |
|---|---|
| Five direct PostgreSQL tenancy/RBAC/claim/audit SQL suites | PASS |
| `npm.cmd test` | 18 passed, 0 failed, 4 skipped by default; all 4 DB integration tests were run separately |
| `npm.cmd run lint` | PASS |
| `npm.cmd run typecheck` | PASS |
| `npm.cmd run build` | PASS; includes `/api/v1/warehouses` |
| Migration clean initialization and checksum rerun | PASS; 17 applied, then 17 skipped |
| `npm.cmd audit` / `npm.cmd audit --omit=dev` | PASS; 0 reported vulnerabilities |
| Local production smoke test | PASS; homepage HTTP 200; missing-provider API HTTP 503; server stopped |

No live provider, production data, or deployment was used. There is no
warehouse UI or browser authentication flow to test.
