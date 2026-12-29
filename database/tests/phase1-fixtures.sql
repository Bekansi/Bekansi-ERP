\set ON_ERROR_STOP on

DO $$
BEGIN
  CREATE ROLE tenant_a_app NOLOGIN;
EXCEPTION WHEN duplicate_object THEN NULL;
END;
$$;

DO $$
BEGIN
  CREATE ROLE tenant_a_admin_app NOLOGIN;
EXCEPTION WHEN duplicate_object THEN NULL;
END;
$$;

DO $$
BEGIN
  CREATE ROLE tenant_a_ordinary_app NOLOGIN;
EXCEPTION WHEN duplicate_object THEN NULL;
END;
$$;

DO $$
BEGIN
  CREATE ROLE tenant_b_app NOLOGIN;
EXCEPTION WHEN duplicate_object THEN NULL;
END;
$$;

GRANT USAGE ON SCHEMA public TO
  tenant_a_app, tenant_a_admin_app, tenant_a_ordinary_app, tenant_b_app;
GRANT SELECT, INSERT, UPDATE, DELETE
ON tenants, companies, branches, roles, permissions, role_permissions,
   users, user_roles, audit_events, user_branch_access
TO tenant_a_app, tenant_a_admin_app, tenant_a_ordinary_app, tenant_b_app;
GRANT SELECT ON audit_event_order
TO tenant_a_app, tenant_a_admin_app, tenant_a_ordinary_app, tenant_b_app;
GRANT EXECUTE ON FUNCTION submit_approval(UUID, UUID, TEXT, TEXT, TEXT, TEXT),
  decide_approval(UUID, BOOLEAN, TEXT),
  consume_approval(UUID, UUID, TEXT, TEXT, TEXT, TEXT),
  claim_idempotency_operation(TEXT, TEXT),
  complete_idempotency_operation(TEXT, TEXT, JSONB)
TO tenant_a_app, tenant_a_admin_app, tenant_a_ordinary_app, tenant_b_app;

INSERT INTO app_private.tenant_context_keys(key_name, secret)
VALUES (
  'active',
  decode(
    '7068617365312d706f7374677265732d746573742d7369676e696e672d6b65792d6f6e6c792d6e6f742d666f722d70726f64756374696f6e2d32303236',
    'hex'
  )
)
ON CONFLICT (key_name) DO UPDATE
SET secret = EXCLUDED.secret, updated_at = clock_timestamp();

INSERT INTO tenants(id, name, slug)
VALUES
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Phase 1 Tenant A', 'phase1-tenant-a'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'Phase 1 Tenant B', 'phase1-tenant-b')
ON CONFLICT (id) DO NOTHING;

INSERT INTO companies(id, tenant_id, name)
VALUES
  ('11111111-1111-1111-1111-111111111111',
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Phase 1 Company A'),
  ('22222222-2222-2222-2222-222222222222',
   'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'Phase 1 Company B')
ON CONFLICT (id) DO NOTHING;

INSERT INTO branches(id, tenant_id, company_id, name, code)
VALUES
  ('aaaa2222-2222-2222-2222-aaaaaaaaaaaa',
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
   '11111111-1111-1111-1111-111111111111', 'Phase 1 Branch A1', 'P1A1'),
  ('aaaa2223-2222-2222-2222-aaaaaaaaaaaa',
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
   '11111111-1111-1111-1111-111111111111', 'Phase 1 Branch A2', 'P1A2'),
  ('bbbb2222-2222-2222-2222-bbbbbbbbbbbb',
   'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
   '22222222-2222-2222-2222-222222222222', 'Phase 1 Branch B1', 'P1B1')
ON CONFLICT (id) DO NOTHING;

INSERT INTO roles(id, tenant_id, name)
VALUES
  ('aaaa1111-1111-1111-1111-aaaaaaaaaaaa',
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Phase 1 Tenant A Admin'),
  ('aaaa1112-1111-1111-1111-aaaaaaaaaaaa',
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Phase 1 Tenant A Ordinary'),
  ('bbbb1111-1111-1111-1111-bbbbbbbbbbbb',
   'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'Phase 1 Tenant B Admin')
ON CONFLICT (id) DO NOTHING;

INSERT INTO users(id, tenant_id, auth_subject, email, display_name)
VALUES
  ('aaaa0000-0000-0000-0000-000000000001',
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
   'aaaa0000-0000-0000-0000-000000000101',
   'phase1-a-admin@example.invalid', 'Phase 1 Tenant A Admin'),
  ('aaaa0000-0000-0000-0000-000000000002',
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
   'aaaa0000-0000-0000-0000-000000000102',
   'phase1-a-user@example.invalid', 'Phase 1 Tenant A User'),
  ('bbbb0000-0000-0000-0000-000000000001',
   'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
   'bbbb0000-0000-0000-0000-000000000101',
   'phase1-b-admin@example.invalid', 'Phase 1 Tenant B Admin')
ON CONFLICT (id) DO NOTHING;

INSERT INTO user_roles(tenant_id, user_id, role_id)
VALUES
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
   'aaaa0000-0000-0000-0000-000000000001',
   'aaaa1111-1111-1111-1111-aaaaaaaaaaaa'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
   'aaaa0000-0000-0000-0000-000000000002',
   'aaaa1112-1111-1111-1111-aaaaaaaaaaaa'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
   'bbbb0000-0000-0000-0000-000000000001',
   'bbbb1111-1111-1111-1111-bbbbbbbbbbbb')
ON CONFLICT DO NOTHING;

INSERT INTO role_permissions(tenant_id, role_id, permission_id)
SELECT roles.tenant_id, assignments.role_id, permissions.id
FROM (
  VALUES
    ('aaaa1111-1111-1111-1111-aaaaaaaaaaaa'::UUID, 'rbac.role.manage'),
    ('aaaa1111-1111-1111-1111-aaaaaaaaaaaa'::UUID, 'rbac.user.manage'),
    ('aaaa1111-1111-1111-1111-aaaaaaaaaaaa'::UUID, 'company.manage'),
    ('aaaa1111-1111-1111-1111-aaaaaaaaaaaa'::UUID, 'branch.manage'),
    ('aaaa1111-1111-1111-1111-aaaaaaaaaaaa'::UUID, 'warehouse.manage'),
    ('aaaa1111-1111-1111-1111-aaaaaaaaaaaa'::UUID, 'branch.access.manage'),
    ('aaaa1111-1111-1111-1111-aaaaaaaaaaaa'::UUID, 'audit.read'),
    ('aaaa1111-1111-1111-1111-aaaaaaaaaaaa'::UUID, 'approval.request'),
    ('aaaa1111-1111-1111-1111-aaaaaaaaaaaa'::UUID, 'approval.decide'),
    ('aaaa1111-1111-1111-1111-aaaaaaaaaaaa'::UUID, 'operation.execute'),
    ('aaaa1112-1111-1111-1111-aaaaaaaaaaaa'::UUID, 'approval.request'),
    ('aaaa1112-1111-1111-1111-aaaaaaaaaaaa'::UUID, 'operation.execute'),
    ('bbbb1111-1111-1111-1111-bbbbbbbbbbbb'::UUID, 'rbac.role.manage'),
    ('bbbb1111-1111-1111-1111-bbbbbbbbbbbb'::UUID, 'platform.tenant.manage'),
    ('bbbb1111-1111-1111-1111-bbbbbbbbbbbb'::UUID, 'branch.access.manage'),
    ('bbbb1111-1111-1111-1111-bbbbbbbbbbbb'::UUID, 'audit.read'),
    ('bbbb1111-1111-1111-1111-bbbbbbbbbbbb'::UUID, 'approval.request'),
    ('bbbb1111-1111-1111-1111-bbbbbbbbbbbb'::UUID, 'operation.execute')
) AS assignments(role_id, permission_code)
JOIN permissions ON permissions.code = assignments.permission_code
JOIN roles ON roles.id = assignments.role_id
ON CONFLICT DO NOTHING;

DELETE FROM role_permissions AS assignments
USING permissions
WHERE assignments.permission_id = permissions.id
  AND assignments.role_id = 'bbbb1111-1111-1111-1111-bbbbbbbbbbbb'
  AND permissions.code = 'approval.decide';

INSERT INTO user_branch_access(tenant_id, user_id, branch_id, granted_by)
VALUES
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
   'aaaa0000-0000-0000-0000-000000000001',
   'aaaa2222-2222-2222-2222-aaaaaaaaaaaa',
   'aaaa0000-0000-0000-0000-000000000001'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
   'aaaa0000-0000-0000-0000-000000000001',
   'aaaa2223-2222-2222-2222-aaaaaaaaaaaa',
   'aaaa0000-0000-0000-0000-000000000001'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
   'aaaa0000-0000-0000-0000-000000000002',
   'aaaa2223-2222-2222-2222-aaaaaaaaaaaa',
   'aaaa0000-0000-0000-0000-000000000001'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
   'bbbb0000-0000-0000-0000-000000000001',
   'bbbb2222-2222-2222-2222-bbbbbbbbbbbb',
   'bbbb0000-0000-0000-0000-000000000001')
ON CONFLICT DO NOTHING;
