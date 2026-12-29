\set ON_ERROR_STOP on
\echo '=== Tenant A isolation ==='
SELECT jsonb_build_object(
  'sub', 'aaaa0000-0000-0000-0000-000000000101',
  'tenant_id', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
  'branch_id', 'aaaa2222-2222-2222-2222-aaaaaaaaaaaa',
  'request_id', gen_random_uuid(),
  'exp', floor(extract(epoch FROM clock_timestamp()))::BIGINT + 60
)::TEXT AS phase1_payload \gset
SELECT set_config('app.tenant_context', :'phase1_payload', false);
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
  false
);
SET ROLE tenant_a_app;

DO $$
DECLARE
  own_companies INTEGER;
  foreign_companies INTEGER;
  own_branches INTEGER;
  foreign_branches INTEGER;
BEGIN
  SELECT count(*) INTO own_companies FROM companies;
  SELECT count(*) INTO foreign_companies
  FROM companies WHERE tenant_id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
  SELECT count(*) INTO own_branches FROM branches;
  SELECT count(*) INTO foreign_branches
  FROM branches WHERE tenant_id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
  IF own_companies <> 1 OR foreign_companies <> 0
     OR own_branches <> 2 OR foreign_branches <> 0 THEN
    RAISE EXCEPTION 'Tenant A isolation failed';
  END IF;
  RAISE NOTICE 'PASS: Tenant A sees only authorized tenant and branch rows';
END;
$$;

DO $$
BEGIN
  BEGIN
    INSERT INTO companies(id, tenant_id, name)
    VALUES (
      '99999999-9999-9999-9999-999999999999',
      'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
      'Unauthorized cross-tenant insert'
    );
    RAISE EXCEPTION 'FAIL: cross-tenant INSERT was accepted';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'PASS: cross-tenant INSERT rejected';
  END;
END;
$$;

DO $$
DECLARE
  changed INTEGER;
BEGIN
  UPDATE companies SET name = 'Unauthorized update'
  WHERE id = '22222222-2222-2222-2222-222222222222';
  GET DIAGNOSTICS changed = ROW_COUNT;
  IF changed <> 0 THEN RAISE EXCEPTION 'Cross-tenant UPDATE affected a row'; END IF;
  DELETE FROM companies
  WHERE id = '22222222-2222-2222-2222-222222222222';
  GET DIAGNOSTICS changed = ROW_COUNT;
  IF changed <> 0 THEN RAISE EXCEPTION 'Cross-tenant DELETE affected a row'; END IF;
  RAISE NOTICE 'PASS: cross-tenant UPDATE and DELETE affect zero rows';
END;
$$;

RESET ROLE;
\echo '=== Tenant B isolation ==='
SELECT jsonb_build_object(
  'sub', 'bbbb0000-0000-0000-0000-000000000101',
  'tenant_id', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
  'branch_id', 'bbbb2222-2222-2222-2222-bbbbbbbbbbbb',
  'request_id', gen_random_uuid(),
  'exp', floor(extract(epoch FROM clock_timestamp()))::BIGINT + 60
)::TEXT AS phase1_payload \gset
SELECT set_config('app.tenant_context', :'phase1_payload', false);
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
  false
);
SET ROLE tenant_b_app;

DO $$
DECLARE
  own_companies INTEGER;
  foreign_companies INTEGER;
  own_branches INTEGER;
  foreign_branches INTEGER;
BEGIN
  SELECT count(*) INTO own_companies FROM companies;
  SELECT count(*) INTO foreign_companies
  FROM companies WHERE tenant_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  SELECT count(*) INTO own_branches FROM branches;
  SELECT count(*) INTO foreign_branches
  FROM branches WHERE tenant_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  IF own_companies <> 1 OR foreign_companies <> 0
     OR own_branches <> 1 OR foreign_branches <> 0 THEN
    RAISE EXCEPTION 'Tenant B isolation failed';
  END IF;
  RAISE NOTICE 'PASS: Tenant B sees only authorized tenant and branch rows';
END;
$$;

RESET ROLE;
