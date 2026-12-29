# Idempotency Test Report

**Status: PASS for generic database idempotency primitive cases. Business posting integration is NOT VERIFIED.**

## Executed cases

The `maker-checker approvals and idempotency are transaction-safe and
replay-protected` integration test ran against local PostgreSQL 17.12 as part
of `npm.cmd run test:postgres`.

- A claimed operation inside a failed transaction rolled back and could be
  claimed again.
- Two concurrent requests for the same key/hash produced exactly one
  `claimed` result and one `replay`.
- Repeated completed request returned the stored result.
- Reusing a key with a different request hash was rejected.
- Approval consumption and idempotency operations were tested under
  transaction rollback.

Final database integration run: 4 tests passed, 0 failed, 0 skipped. The
database cases were explicitly run rather than counted as passing from their
default skip state.

## Limitations

These are generic primitives only. No accounting journal, invoice, payment,
stock movement, or other business posting currently uses an idempotency key in
the same transaction as its business and audit writes.
