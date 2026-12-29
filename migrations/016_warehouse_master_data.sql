INSERT INTO permissions(code, description)
VALUES (
  'warehouse.manage',
  'Create and manage warehouses within authorized branches'
)
ON CONFLICT (code) DO NOTHING;

CREATE TABLE warehouses (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE RESTRICT,
  branch_id UUID NOT NULL,
  code TEXT NOT NULL
    CHECK (code ~ '^[A-Z0-9][A-Z0-9_-]{0,31}$'),
  name TEXT NOT NULL
    CHECK (length(btrim(name)) BETWEEN 1 AND 120),
  active BOOLEAN NOT NULL DEFAULT true,
  created_by UUID NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (tenant_id, branch_id, code),
  UNIQUE (id, tenant_id),
  FOREIGN KEY (branch_id, tenant_id)
    REFERENCES branches(id, tenant_id)
    ON DELETE RESTRICT,
  FOREIGN KEY (created_by, tenant_id)
    REFERENCES users(id, tenant_id)
    ON DELETE RESTRICT
);

CREATE INDEX warehouses_tenant_branch_idx
  ON warehouses(tenant_id, branch_id);

ALTER TABLE warehouses ENABLE ROW LEVEL SECURITY;

CREATE POLICY warehouses_select ON warehouses
  FOR SELECT
  USING (
    tenant_id = current_tenant_id()
    AND has_branch_access(branch_id)
  );

CREATE POLICY warehouses_insert ON warehouses
  FOR INSERT
  WITH CHECK (
    tenant_id = current_tenant_id()
    AND has_current_branch_access(branch_id)
    AND has_permission('warehouse.manage')
  );

CREATE POLICY warehouses_update ON warehouses
  FOR UPDATE
  USING (
    tenant_id = current_tenant_id()
    AND has_current_branch_access(branch_id)
    AND has_permission('warehouse.manage')
  )
  WITH CHECK (
    tenant_id = current_tenant_id()
    AND has_current_branch_access(branch_id)
    AND has_permission('warehouse.manage')
  );

REVOKE ALL ON TABLE warehouses FROM PUBLIC, bekansi_runtime, bekansi_app;

CREATE TRIGGER warehouses_append_audit
AFTER INSERT OR UPDATE OR DELETE ON warehouses
FOR EACH ROW EXECUTE FUNCTION append_row_audit_event();

CREATE OR REPLACE FUNCTION list_branch_warehouses()
RETURNS SETOF public.warehouses
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, public, app_private, pg_temp
AS $$
DECLARE
  tenant_id UUID := public.current_tenant_id();
  branch_id UUID := public.current_branch_id();
BEGIN
  IF tenant_id IS NULL
     OR branch_id IS NULL
     OR NOT public.has_current_branch_access(branch_id) THEN
    RAISE EXCEPTION 'Authorized branch context is required'
      USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
  SELECT warehouse.*
  FROM public.warehouses AS warehouse
  WHERE warehouse.tenant_id = tenant_id
    AND warehouse.branch_id = branch_id
  ORDER BY warehouse.code;
END;
$$;

CREATE OR REPLACE FUNCTION create_warehouse(
  requested_code TEXT,
  requested_name TEXT
)
RETURNS public.warehouses
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, public, app_private, pg_temp
AS $$
DECLARE
  tenant_id UUID := public.current_tenant_id();
  actor_id UUID := public.current_user_id();
  branch_id UUID := public.current_branch_id();
  created_warehouse public.warehouses;
BEGIN
  IF tenant_id IS NULL
     OR actor_id IS NULL
     OR branch_id IS NULL
     OR NOT public.has_current_branch_access(branch_id)
     OR NOT public.has_permission('warehouse.manage') THEN
    RAISE EXCEPTION 'Warehouse management permission is required'
      USING ERRCODE = '42501';
  END IF;

  IF requested_code IS NULL
     OR btrim(requested_code) !~ '^[A-Za-z0-9][A-Za-z0-9_-]{0,31}$'
     OR requested_name IS NULL
     OR length(btrim(requested_name)) NOT BETWEEN 1 AND 120 THEN
    RAISE EXCEPTION 'Warehouse code or name is invalid'
      USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.warehouses (
    tenant_id, branch_id, code, name, created_by
  )
  VALUES (
    tenant_id, branch_id, upper(btrim(requested_code)),
    btrim(requested_name), actor_id
  )
  RETURNING * INTO created_warehouse;

  RETURN created_warehouse;
END;
$$;

REVOKE ALL ON FUNCTION list_branch_warehouses() FROM PUBLIC;
REVOKE ALL ON FUNCTION create_warehouse(TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION list_branch_warehouses() TO bekansi_runtime;
GRANT EXECUTE ON FUNCTION create_warehouse(TEXT, TEXT) TO bekansi_runtime;
