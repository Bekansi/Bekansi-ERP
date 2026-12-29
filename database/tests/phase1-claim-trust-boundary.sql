\set ON_ERROR_STOP on
\echo '=== Unsigned tenant claims are ignored ==='
BEGIN;
SET LOCAL ROLE tenant_a_app;
SELECT set_config(
  'request.jwt.claims',
  '{"tenant_id":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","user_id":"aaaa0000-0000-0000-0000-000000000001"}',
  true
);
DO $$
BEGIN
  IF current_tenant_id() IS NOT NULL OR EXISTS (SELECT 1 FROM companies) THEN
    RAISE EXCEPTION 'FAIL: unsigned GUC claim authorized tenant access';
  END IF;
  RAISE NOTICE 'PASS: caller-controlled request.jwt.claims is ignored';
END;
$$;
ROLLBACK;

\echo '=== Changing unsigned claims cannot change verified identity ==='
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
DO $$
BEGIN
  IF current_tenant_id() IS DISTINCT FROM
     'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'::UUID THEN
    RAISE EXCEPTION 'FAIL: valid signed context did not resolve';
  END IF;
END;
$$;
SELECT set_config(
  'request.jwt.claims',
  '{"tenant_id":"bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb","user_id":"bbbb0000-0000-0000-0000-000000000001"}',
  true
);
DO $$
BEGIN
  IF current_tenant_id() IS DISTINCT FROM
     'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'::UUID THEN
    RAISE EXCEPTION 'FAIL: unsigned claim mutation changed signed identity';
  END IF;
  RAISE NOTICE 'PASS: changing request.jwt.claims does not change signed identity';
END;
$$;
ROLLBACK;
