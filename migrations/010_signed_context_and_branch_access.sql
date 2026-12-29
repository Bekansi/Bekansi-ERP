CREATE SCHEMA IF NOT EXISTS app_private;
REVOKE ALL ON SCHEMA app_private FROM PUBLIC;

CREATE TABLE app_private.tenant_context_keys (
  key_name TEXT PRIMARY KEY CHECK (key_name = 'active'),
  secret BYTEA NOT NULL CHECK (octet_length(secret) >= 32),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

REVOKE ALL ON app_private.tenant_context_keys FROM PUBLIC;

CREATE OR REPLACE FUNCTION app_private.verified_tenant_context()
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, public, app_private, pg_temp
AS $$
DECLARE
  payload TEXT;
  supplied_signature TEXT;
  expected_signature TEXT;
  signing_secret BYTEA;
  context JSONB;
  expires_at BIGINT;
BEGIN
  payload := NULLIF(current_setting('app.tenant_context', true), '');
  supplied_signature := NULLIF(
    current_setting('app.tenant_context_signature', true),
    ''
  );
  IF payload IS NULL OR length(payload) > 2048
     OR supplied_signature !~ '^[0-9a-f]{64}$' THEN
    RETURN NULL;
  END IF;

  SELECT secret INTO signing_secret
  FROM app_private.tenant_context_keys
  WHERE key_name = 'active';
  IF signing_secret IS NULL THEN
    RETURN NULL;
  END IF;

  expected_signature := encode(
    public.hmac(payload, signing_secret, 'sha256'),
    'hex'
  );
  IF expected_signature <> supplied_signature THEN
    RETURN NULL;
  END IF;

  context := payload::JSONB;
  IF jsonb_typeof(context) <> 'object'
     OR context ->> 'sub' IS NULL
     OR context ->> 'tenant_id' IS NULL
     OR context ->> 'request_id' IS NULL
     OR context ->> 'exp' IS NULL
     OR context ->> 'tenant_id' !~
       '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
     OR context ->> 'request_id' !~
       '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
     OR context ->> 'exp' !~ '^[0-9]{1,12}$' THEN
    RETURN NULL;
  END IF;

  PERFORM (context ->> 'tenant_id')::UUID;
  PERFORM (context ->> 'sub')::UUID;
  PERFORM (context ->> 'request_id')::UUID;
  expires_at := (context ->> 'exp')::BIGINT;
  IF expires_at <= floor(extract(epoch FROM clock_timestamp()))
     OR expires_at > floor(extract(epoch FROM clock_timestamp())) + 90 THEN
    RETURN NULL;
  END IF;

  IF context ->> 'branch_id' IS NOT NULL THEN
    IF context ->> 'branch_id' !~
      '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' THEN
      RETURN NULL;
    END IF;
    PERFORM (context ->> 'branch_id')::UUID;
  END IF;

  RETURN context;
EXCEPTION
  WHEN invalid_text_representation OR invalid_parameter_value
       OR numeric_value_out_of_range THEN
    RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION app_private.verified_tenant_context() FROM PUBLIC;

CREATE OR REPLACE FUNCTION current_tenant_id()
RETURNS UUID
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, public, app_private, pg_temp
AS $$
DECLARE
  context JSONB;
  tenant_id UUID;
BEGIN
  context := app_private.verified_tenant_context();
  IF context IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT u.tenant_id INTO tenant_id
  FROM public.users AS u
  WHERE u.auth_subject = context ->> 'sub'
    AND u.tenant_id = (context ->> 'tenant_id')::UUID
    AND u.active;
  RETURN tenant_id;
EXCEPTION
  WHEN invalid_text_representation THEN
    RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION current_user_id()
RETURNS UUID
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, public, app_private, pg_temp
AS $$
DECLARE
  context JSONB;
  user_id UUID;
BEGIN
  context := app_private.verified_tenant_context();
  IF context IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT u.id INTO user_id
  FROM public.users AS u
  WHERE u.auth_subject = context ->> 'sub'
    AND u.tenant_id = (context ->> 'tenant_id')::UUID
    AND u.active;
  RETURN user_id;
EXCEPTION
  WHEN invalid_text_representation THEN
    RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION current_branch_id()
RETURNS UUID
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, public, app_private, pg_temp
AS $$
DECLARE
  context JSONB;
BEGIN
  context := app_private.verified_tenant_context();
  IF context IS NULL OR context ->> 'branch_id' IS NULL THEN
    RETURN NULL;
  END IF;
  RETURN (context ->> 'branch_id')::UUID;
EXCEPTION
  WHEN invalid_text_representation THEN
    RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION current_request_id()
RETURNS UUID
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, public, app_private, pg_temp
AS $$
DECLARE
  context JSONB;
BEGIN
  context := app_private.verified_tenant_context();
  IF context IS NULL THEN
    RETURN NULL;
  END IF;
  RETURN (context ->> 'request_id')::UUID;
EXCEPTION
  WHEN invalid_text_representation THEN
    RETURN NULL;
END;
$$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'branches_id_tenant_unique'
  ) THEN
    ALTER TABLE branches
      ADD CONSTRAINT branches_id_tenant_unique UNIQUE (id, tenant_id);
  END IF;
END;
$$;

CREATE TABLE user_branch_access (
  tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE RESTRICT,
  user_id UUID NOT NULL,
  branch_id UUID NOT NULL,
  granted_by UUID NOT NULL,
  granted_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (tenant_id, user_id, branch_id),
  FOREIGN KEY (user_id, tenant_id)
    REFERENCES users(id, tenant_id) ON DELETE CASCADE,
  FOREIGN KEY (branch_id, tenant_id)
    REFERENCES branches(id, tenant_id) ON DELETE CASCADE,
  FOREIGN KEY (granted_by, tenant_id)
    REFERENCES users(id, tenant_id) ON DELETE RESTRICT
);

CREATE INDEX user_branch_access_user_idx
  ON user_branch_access(tenant_id, user_id);

CREATE OR REPLACE FUNCTION has_branch_access(target_branch_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, app_private, pg_temp
AS $$
  SELECT target_branch_id IS NOT NULL
    AND current_tenant_id() IS NOT NULL
    AND current_user_id() IS NOT NULL
    AND EXISTS (
      SELECT 1
      FROM public.user_branch_access AS access
      WHERE access.tenant_id = current_tenant_id()
        AND access.user_id = current_user_id()
        AND access.branch_id = target_branch_id
    );
$$;

CREATE OR REPLACE FUNCTION has_current_branch_access(target_branch_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, app_private, pg_temp
AS $$
  SELECT current_branch_id() = target_branch_id
    AND has_branch_access(target_branch_id);
$$;

CREATE OR REPLACE FUNCTION has_permission(required_permission TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, app_private, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.user_roles AS ur
    JOIN public.role_permissions AS rp ON rp.role_id = ur.role_id
    JOIN public.permissions AS p ON p.id = rp.permission_id
    WHERE ur.tenant_id = current_tenant_id()
      AND ur.user_id = current_user_id()
      AND p.code = required_permission
  );
$$;

INSERT INTO permissions(code, description)
VALUES ('branch.access.manage', 'Grant and revoke tenant user branch membership')
ON CONFLICT (code) DO NOTHING;

ALTER TABLE user_branch_access ENABLE ROW LEVEL SECURITY;

CREATE POLICY user_branch_access_select ON user_branch_access
  FOR SELECT
  USING (
    tenant_id = current_tenant_id()
    AND (
      user_id = current_user_id()
      OR has_permission('branch.access.manage')
    )
  );

CREATE POLICY user_branch_access_insert ON user_branch_access
  FOR INSERT
  WITH CHECK (
    tenant_id = current_tenant_id()
    AND user_id <> current_user_id()
    AND granted_by = current_user_id()
    AND has_permission('branch.access.manage')
  );

CREATE POLICY user_branch_access_delete ON user_branch_access
  FOR DELETE
  USING (
    tenant_id = current_tenant_id()
    AND user_id <> current_user_id()
    AND has_permission('branch.access.manage')
  );

DROP POLICY IF EXISTS tenant_isolation_branches_select ON branches;
CREATE POLICY tenant_isolation_branches_select ON branches
  FOR SELECT
  USING (
    tenant_id = current_tenant_id()
    AND has_branch_access(id)
  );

DROP POLICY IF EXISTS tenant_isolation_branches_modify ON branches;
CREATE POLICY tenant_isolation_branches_modify ON branches
  FOR INSERT
  WITH CHECK (
    tenant_id = current_tenant_id()
    AND has_permission('branch.manage')
  );

DROP POLICY IF EXISTS tenant_isolation_branches_update ON branches;
CREATE POLICY tenant_isolation_branches_update ON branches
  FOR UPDATE
  USING (
    tenant_id = current_tenant_id()
    AND has_permission('branch.manage')
    AND has_branch_access(id)
  )
  WITH CHECK (
    tenant_id = current_tenant_id()
    AND has_permission('branch.manage')
    AND has_branch_access(id)
  );

DROP POLICY IF EXISTS tenant_isolation_branches_delete ON branches;
CREATE POLICY tenant_isolation_branches_delete ON branches
  FOR DELETE
  USING (
    tenant_id = current_tenant_id()
    AND has_permission('branch.manage')
    AND has_branch_access(id)
  );

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'bekansi_runtime') THEN
    CREATE ROLE bekansi_runtime
      NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
  END IF;
END;
$$;

ALTER ROLE bekansi_runtime
  NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
GRANT USAGE ON SCHEMA public TO bekansi_runtime;
REVOKE ALL ON schema_migrations, audit_event_order FROM PUBLIC, bekansi_runtime;
GRANT SELECT ON users, branches, user_branch_access,
  audit_events, audit_event_order TO bekansi_runtime;

REVOKE ALL ON FUNCTION current_tenant_id() FROM PUBLIC;
REVOKE ALL ON FUNCTION current_user_id() FROM PUBLIC;
REVOKE ALL ON FUNCTION current_branch_id() FROM PUBLIC;
REVOKE ALL ON FUNCTION current_request_id() FROM PUBLIC;
REVOKE ALL ON FUNCTION has_permission(TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION has_branch_access(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION has_current_branch_access(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION verify_audit_hash_chain(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION set_audit_event_hash() FROM PUBLIC;
REVOKE ALL ON FUNCTION prevent_audit_event_mutation() FROM PUBLIC;

GRANT EXECUTE ON FUNCTION current_tenant_id() TO bekansi_runtime;
GRANT EXECUTE ON FUNCTION current_user_id() TO bekansi_runtime;
GRANT EXECUTE ON FUNCTION current_branch_id() TO bekansi_runtime;
GRANT EXECUTE ON FUNCTION current_request_id() TO bekansi_runtime;
GRANT EXECUTE ON FUNCTION has_permission(TEXT) TO bekansi_runtime;
GRANT EXECUTE ON FUNCTION has_branch_access(UUID) TO bekansi_runtime;
GRANT EXECUTE ON FUNCTION has_current_branch_access(UUID) TO bekansi_runtime;
GRANT EXECUTE ON FUNCTION verify_audit_hash_chain(UUID) TO bekansi_runtime;
GRANT EXECUTE ON FUNCTION set_audit_event_hash() TO bekansi_runtime;
GRANT EXECUTE ON FUNCTION prevent_audit_event_mutation() TO bekansi_runtime;

DO $$
DECLARE
  role_name TEXT;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'bekansi_app') THEN
    GRANT bekansi_runtime TO bekansi_app;
    EXECUTE 'ALTER ROLE bekansi_app NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS';
    EXECUTE 'REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA public FROM bekansi_app';
    EXECUTE 'REVOKE ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public FROM bekansi_app';
    EXECUTE 'REVOKE CREATE ON SCHEMA public FROM bekansi_app';
    GRANT USAGE ON SCHEMA public TO bekansi_app;
  END IF;

  FOREACH role_name IN ARRAY ARRAY[
    'tenant_a_app',
    'tenant_a_admin_app',
    'tenant_a_ordinary_app',
    'tenant_b_app'
  ]
  LOOP
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = role_name) THEN
      EXECUTE format(
        'REVOKE ALL PRIVILEGES ON schema_migrations, audit_event_order FROM %I',
        role_name
      );
      EXECUTE format(
        'GRANT EXECUTE ON FUNCTION current_tenant_id(), current_user_id(), current_branch_id(), current_request_id(), has_permission(TEXT), has_branch_access(UUID), has_current_branch_access(UUID), verify_audit_hash_chain(UUID), set_audit_event_hash(), prevent_audit_event_mutation() TO %I',
        role_name
      );
    END IF;
  END LOOP;
END;
$$;

REVOKE CREATE ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO bekansi_runtime;
