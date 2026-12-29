# Production Readiness Checklist

**Overall: BLOCKED. No production deployment or production assessment was performed.**

| Area | Status | Evidence / next action |
|---|---|---|
| Secret values committed by this change | PASS | No secret values added; `.env.example` contains blank variable entries |
| Provider URL/JWKS configured | NOT VERIFIED | No live provider configured; owner must provide approved values |
| Runtime HMAC key provisioned and rotated | BLOCKED | No runtime key configured; see [key-management runbook](./KEY_MANAGEMENT_RUNBOOK.md), not tested and requires owner approval |
| Production DB credentials | NOT VERIFIED | No production database accessed |
| Production database TLS | NOT VERIFIED | Runtime code requires secure `sslmode` in production; no production endpoint tested |
| Runtime DB role separation | PASS (local) | `bekansi_app` inherits least-privilege runtime role; not superuser/CREATEDB/CREATEROLE/BYPASSRLS |
| Warehouse direct table privileges | PASS (local) | App role has no direct SELECT/INSERT; only guarded functions are executable |
| DBA/superuser resistance | NOT VERIFIED / residual risk | Owners/superusers can bypass RLS, disable triggers, or alter audit data |
| Local PostgreSQL network authentication | BLOCKED for shared use | Loopback `trust` permits local administrator authentication; owner must harden before sharing |
| HTTPS, cookies, CORS, CSRF | NOT VERIFIED | No deployed browser authentication; current API uses bearer tokens and no cookie session |
| Rate limiting and abuse controls | NOT VERIFIED | No rate-limiting layer configured or tested |
| Error/credential logging | PASS for changed API paths | New warehouse and shared session logging omit raw error messages; review remaining deployment logs |
| Dependency vulnerability status | PASS (local lockfile scan) | `npm.cmd audit` and `npm.cmd audit --omit=dev` reported 0 vulnerabilities; this does not assess deployed images or configuration |
| Backup, restore, and disaster recovery | NOT RUN | No backup or restore exercise performed |
| Monitoring and alerting | NOT VERIFIED | No operational monitoring configured |
| Audit WORM/external export | NOT RUN | Audit integrity tested locally; external immutable export absent |
| Financial posting, reversals, tax | NOT VERIFIED | No business posting modules or owner/accountant-approved policy |
| Production smoke test/deployment | NOT RUN | No target or production credentials supplied; no deployment performed |

Do not treat a successful local production build or local database test as
production readiness. Owner approval, operational controls, and a separately
authorized deployment plan remain prerequisites.
