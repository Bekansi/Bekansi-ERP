# Next.js Build and Application Report

**Status: PASS for local tests, static checks, production build, and startup.**
Live authentication provider readiness is NOT VERIFIED.

## Environment

- Node.js `v26.8.1`; npm `11.19.0`.
- Next.js `16.5.3`; React `19.2.3`; TypeScript `5.9.3`.
- Windows PowerShell blocks `npm.ps1`; commands used `npm.cmd` without
  changing machine policy.
- Added `jose`, `server-only`, and `@types/pg` for JWT validation, server-only
  module guards, and strict pg typings. Install audit output reported
  `0 vulnerabilities`.
- `npm.cmd audit` and `npm.cmd audit --omit=dev` both reported 0 vulnerabilities
  for the lockfile dependency graph.
- `.env.local` contains only the `DATABASE_URL` variable name; no provider URL
  or signing-key variables are configured. Values were not printed.

## Checks and results

| Check | Result |
|---|---|
| `npm.cmd test` | PASS — 18 passed, 0 failed, 4 skipped by default because DB integration requires explicit opt-in |
| `npm.cmd run test:postgres` | PASS — 4 passed, 0 failed, 0 skipped against real local PostgreSQL |
| `npm.cmd run lint` | PASS |
| `npm.cmd run typecheck` | PASS |
| `npm.cmd run build` | PASS — Next.js production build succeeded; `/`, `/_not-found`, `/api/v1/session`, and `/api/v1/warehouses` generated |
| Local production homepage | PASS — HTTP 200; expected Bekansi content present |
| Protected API with missing provider config | PASS (fail closed) — HTTP 503 |
| Protected APIs with local ES256/JWKS and database | PASS — session and warehouse API authorization, branch scope, warehouse create/list, and audit tested against real PostgreSQL |
| Application DB privilege boundary | PASS (tested) — runtime has no direct company or warehouse table access; guarded functions are used |

The current production build was started on an OS-assigned ephemeral loopback
port: homepage HTTP 200; protected API with an invalid bearer token and missing
provider configuration HTTP 503. The server was stopped after the smoke test.

## Not verified

- Supabase or another live auth provider, production JWKS, real tenant-user
  provisioning, and production TLS/database settings.
- Application runtime HMAC key provisioning; the test fixture key is
  deterministic and test-only.
- Browser authentication UX or business flows; the UI remains a foundation
  screen and no warehouse management UI exists yet.
- Deployment, external services, production data, or production secrets.
