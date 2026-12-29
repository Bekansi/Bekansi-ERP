# Maker-Checker Test Report

**Status: PASS for the generic database primitive tests. Business posting integration is NOT VERIFIED.**

## Executed cases

The `maker-checker approvals and idempotency are transaction-safe and
replay-protected` integration test ran against local PostgreSQL 17.12 as part
of `npm.cmd run test:postgres`.

- Same maker attempting to decide its own approval: rejected.
- A second user on the wrong branch attempting approval: rejected.
- Independent authorized approver on the required branch: approved.
- Approval consumption in a rolled-back transaction: rolled back and remained
  consumable.
- Authorized consume: succeeded once.
- Repeated consume: rejected.
- Platform tenant-management permission without `approval.decide`: denied.

Final database integration run: 4 tests passed, 0 failed, 0 skipped. The unit
test command skips database integration by default; the database-enabled run
executed these cases directly against PostgreSQL.

## Limitations

No sales, purchasing, inventory, payroll, or finance posting route consumes
these approval functions. No accounting thresholds or approval matrix were
invented. The generic primitive tests do not establish end-to-end business
approval safety.
