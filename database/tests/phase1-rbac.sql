\set ON_ERROR_STOP on
\echo '=== Ordinary tenant user restrictions ==='
BEGIN;
SELECT jsonb_build_object(
  'sub', 'aaaa0000-0000-0000-0000-000000000102',
  'tenant_id', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
  'branch_id', 'aaaa2223-2222-2222-2222-aaaaaaaaaaaa',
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
SET LOCAL ROLE tenant_a_ordinary_app;

DO $$
BEGIN
  BEGIN
    INSERT INTO roles(id, tenant_id, name)
    VALUES (
      '99993333-3333-3333-3333-aaaaaaaaaaaa',
      'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
      'ordinary-user-role'
    );
    RAISE EXCEPTION 'FAIL: ordinary user created a role';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'PASS: ordinary user role creation rejected';
  END;

  BEGIN
    INSERT INTO user_roles(tenant_id, user_id, role_id)
    VALUES (
      'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
      'aaaa0000-0000-0000-0000-000000000002',
      'aaaa1111-1111-1111-1111-aaaaaaaaaaaa'
    );
    RAISE EXCEPTION 'FAIL: ordinary user assigned a privileged role to self';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'PASS: self role assignment rejected';
  END;

  BEGIN
    INSERT INTO user_branch_access(tenant_id, user_id, branch_id, granted_by)
    VALUES (
      'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
      'aaaa0000-0000-0000-0000-000000000002',
      'aaaa2222-2222-2222-2222-aaaaaaaaaaaa',
      'aaaa0000-0000-0000-0000-000000000002'
    );
    RAISE EXCEPTION 'FAIL: ordinary user granted self branch access';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'PASS: self branch-access grant rejected';
  END;
END;
$$;
ROLLBACK;

\echo '=== Tenant administrator restrictions and revocation ==='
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
SET LOCAL ROLE tenant_a_admin_app;

DO $$
BEGIN
  BEGIN
    INSERT INTO user_roles(tenant_id, user_id, role_id)
    VALUES (
      'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
      'aaaa0000-0000-0000-0000-000000000001',
      'aaaa1112-1111-1111-1111-aaaaaaaaaaaa'
    );
    RAISE EXCEPTION 'FAIL: administrator assigned a role to self';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'PASS: administrator self-assignment rejected';
  END;

  BEGIN
    INSERT INTO role_permissions(tenant_id, role_id, permission_id)
    SELECT
      'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
      'aaaa1111-1111-1111-1111-aaaaaaaaaaaa',
      permissions.id
    FROM permissions
    WHERE permissions.code = 'approval.decide';
    RAISE EXCEPTION 'FAIL: administrator changed its assigned role';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'PASS: administrator cannot elevate its assigned role';
  END;
END;
$$;

DO $$
DECLARE
  affected INTEGER;
BEGIN
  DELETE FROM user_roles
  WHERE tenant_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
    AND user_id = 'aaaa0000-0000-0000-0000-000000000002'
    AND role_id = 'aaaa1112-1111-1111-1111-aaaaaaaaaaaa';
  GET DIAGNOSTICS affected = ROW_COUNT;
  IF affected <> 1 THEN
    RAISE EXCEPTION 'Expected an authorized role revocation, got % rows', affected;
  END IF;
  RAISE NOTICE 'PASS: authorized tenant administrator can revoke another user role';
END;
$$;
ROLLBACK;
