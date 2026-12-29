\set ON_ERROR_STOP on
\echo '=== Signed-context audit chain ordering ==='
BEGIN;
SELECT jsonb_build_object(
  'sub', 'aaaa0000-0000-0000-0000-000000000101',
  'tenant_id', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
  'branch_id', 'aaaa2222-2222-2222-2222-aaaaaaaaaaaa',
  'request_id', gen_random_uuid(),
  'exp', floor(extract(epoch FROM clock_timestamp()))::BIGINT + 60
)::TEXT AS phase1_payload \gset
SELECT set_config('app.tenant_context', :'phase1_payload', true);
SELECT set_config(
  'app.tenant_context_signature',
  encode(
    public.hmac(
      convert_to(:'phase1_payload', 'UTF8'),
      (SELECT secret FROM app_private.tenant_context_keys WHERE key_name = 'active'),
      'sha256'
    ),
    'hex'
  ),
  true
);
SET LOCAL ROLE tenant_a_app;

INSERT INTO audit_events(
  tenant_id, actor_id, action, entity_name, entity_id,
  old_value, new_value, event_hash, branch_id, request_id, transaction_id
)
SELECT
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
  'aaaa0000-0000-0000-0000-000000000001',
  'phase1_same_transaction_order',
  'phase1_order_probe',
  'tx-order-' || event_number::TEXT,
  NULL,
  jsonb_build_object('ordinal', event_number),
  'placeholder',
  current_branch_id(),
  current_request_id(),
  pg_current_xact_id()::TEXT
FROM generate_series(1, 30) AS event_number;

DO $$
BEGIN
  IF NOT verify_audit_hash_chain(
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
  ) THEN
    RAISE EXCEPTION 'FAIL: signed tenant audit chain did not verify';
  END IF;
  IF (
    SELECT count(*)
    FROM audit_event_order
    WHERE tenant_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
      AND event_id IN (
        SELECT id FROM audit_events
        WHERE entity_name = 'phase1_order_probe'
          AND action = 'phase1_same_transaction_order'
      )
  ) <> 30 THEN
    RAISE EXCEPTION 'FAIL: event-order metadata is not tenant-visible';
  END IF;
  RAISE NOTICE 'PASS: 30 same-transaction audit events verify in order';
END;
$$;

ROLLBACK;
RESET ROLE;
