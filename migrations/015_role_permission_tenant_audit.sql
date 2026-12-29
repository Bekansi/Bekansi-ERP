ALTER TABLE role_permissions
  ADD COLUMN tenant_id UUID;

UPDATE role_permissions AS assignments
SET tenant_id = role.tenant_id
FROM roles AS role
WHERE role.id = assignments.role_id;

ALTER TABLE role_permissions
  ALTER COLUMN tenant_id SET NOT NULL;

ALTER TABLE role_permissions
  DROP CONSTRAINT IF EXISTS role_permissions_role_id_fkey;

ALTER TABLE role_permissions
  ADD CONSTRAINT role_permissions_role_tenant_fk
  FOREIGN KEY (role_id, tenant_id)
  REFERENCES roles(id, tenant_id)
  ON DELETE CASCADE;

CREATE OR REPLACE FUNCTION append_row_audit_event()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  old_record JSONB;
  new_record JSONB;
  row_record JSONB;
  tenant_id UUID;
  actor_id UUID;
  branch_id UUID;
  entity_id TEXT;
  action_name TEXT;
  principal_name TEXT;
  trusted_database_admin BOOLEAN;
BEGIN
  IF TG_OP = 'INSERT' THEN
    new_record := to_jsonb(NEW);
    row_record := new_record;
    action_name := 'INSERT';
  ELSIF TG_OP = 'UPDATE' THEN
    old_record := to_jsonb(OLD);
    new_record := to_jsonb(NEW);
    IF old_record = new_record THEN
      RETURN NEW;
    END IF;
    row_record := new_record;
    action_name := 'UPDATE';
  ELSE
    old_record := to_jsonb(OLD);
    row_record := old_record;
    action_name := 'DELETE';
  END IF;

  tenant_id := NULLIF(row_record ->> 'tenant_id', '')::UUID;
  actor_id := public.current_user_id();
  principal_name := COALESCE(
    NULLIF(current_setting('role', true), 'none'),
    session_user
  );
  SELECT role.rolsuper OR role.rolbypassrls
  INTO trusted_database_admin
  FROM pg_catalog.pg_roles AS role
  WHERE role.rolname = principal_name;

  IF tenant_id IS NULL
     OR (actor_id IS NULL AND NOT coalesce(trusted_database_admin, false))
     OR (actor_id IS NOT NULL
       AND tenant_id IS DISTINCT FROM public.current_tenant_id()) THEN
    RAISE EXCEPTION 'A trusted tenant actor is required for audited writes';
  END IF;

  branch_id := COALESCE(
    NULLIF(row_record ->> 'branch_id', '')::UUID,
    CASE
      WHEN TG_TABLE_NAME = 'branches'
        THEN NULLIF(row_record ->> 'id', '')::UUID
      ELSE public.current_branch_id()
    END
  );
  entity_id := COALESCE(
    row_record ->> 'id',
    NULLIF(concat_ws(':', row_record ->> 'tenant_id', row_record ->> 'user_id',
      row_record ->> 'role_id', row_record ->> 'permission_id',
      row_record ->> 'branch_id'), ''),
    'unknown'
  );

  INSERT INTO public.audit_events (
    tenant_id, actor_id, action, entity_name, entity_id,
    old_value, new_value, branch_id, request_id, transaction_id,
    database_principal, event_hash
  )
  VALUES (
    tenant_id,
    actor_id,
    action_name,
    TG_TABLE_NAME,
    entity_id,
    old_record,
    new_record,
    branch_id,
    public.current_request_id(),
    pg_current_xact_id()::TEXT,
    principal_name,
    ''
  );

  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$$;
