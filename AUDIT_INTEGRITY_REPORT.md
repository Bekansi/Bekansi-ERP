# Audit Integrity Report

**Status: PASS for tested PostgreSQL audit generation, append-only protection,
rollback, and hash-chain verification.**

## Verified controls

| Check | Status | Evidence |
|---|---|---|
| Automatic audit event creation | PASS | Company INSERT/UPDATE/DELETE and approval changes create trigger-backed rows |
| Warehouse master-data audit | PASS | Guarded warehouse INSERT records tenant, actor, branch, before/after state, and chain hash |
| Actor and tenant attribution | PASS | Authenticated application writes resolve actor and tenant from signed context |
| Branch/request/transaction metadata | PASS | Company write events contain selected branch, request UUID, and transaction ID |
| Privileged bootstrap principal | PASS (logged) | Contextless superuser bootstrap events record database principal with nullable app actor |
| Before/after state references | PASS | Trigger records old/new JSONB row state |
| Unauthorized tenant UPDATE/DELETE | PASS | RLS exposes no mutable rows; operations affect zero rows |
| Table-owner UPDATE/DELETE | PASS (tested) | Append-only trigger raises `audit_events is append-only` |
| Application direct audit-table DML | PASS (denied) | Restricted runtime role has read-only audit access |
| Hash-chain integrity | PASS | Chain verified after trigger-generated events and direct 30-event transaction |
| Cascading role-permission deletion | PASS | Migration 015 preserves child tenant identity; INSERT/DELETE events and chain verified after parent-role cascade |
| Rollback coupling | PASS | Failed company write transaction leaves neither row nor audit events |
| Duplicate operation protection | PASS (generic primitive) | Concurrent same-key claims return one claim and one replay |
| Invalid/foreign tenant chain verification | PASS (tested) | Signed scope and audit permission required |
| External immutable/WORM export | NOT RUN | No external audit integration configured |

Migrations 011 and 013 add transaction-coupled audit functions and metadata;
migration 015 fixes cascade-safe tenant attribution for role-permission rows;
migration 016 attaches the same audit trigger to warehouses.
Existing migration 007's per-tenant advisory lock and side-table event ordering
remain in place; migration 013 updates the chain input for metadata while
preserving compatibility with prior rows whose added metadata is NULL.

## Test evidence

- `phase1-audit-owner.sql`: table-owner update and delete probes rejected.
- `phase1-audit-order.sql`: 30 events in one transaction were ordered and
  verified; the test transaction rolled back.
- `test:postgres`: four tests passed, including committed/rolled-back audited
  writes, actor/tenant/branch/request/transaction attribution, chain
  verification, maker-checker audit, concurrent idempotency, role deletion
  with audited cascading permission removal, and an audited warehouse create.
- Migration runner checksum mismatch injection was rejected; the journal hash
  was restored and matching rerun succeeded.

## Privileged residual risks

- PostgreSQL superusers and table owners can alter/replace triggers, disable
  RLS, or change the audit tables. These controls are not tamper-proof against
  a compromised database administrator.
- The local database allows loopback `trust` authentication. It was not
  changed; any local process can assume PostgreSQL administrator access.
- The HMAC signature comparison is ordinary PostgreSQL text equality; a
  constant-time comparison property was not established.
- Audit events can contain full row JSON, including user-related fields. Audit
  reads are restricted by `audit.read`, but retention, access review, and
  external immutable backups still require operational design.
- Audit-chain verification and failure behavior were tested locally only; no
  high-load, backup/restore, key-rotation, or production audit exercise ran.
