CREATE OR REPLACE FUNCTION list_branch_warehouses()
RETURNS SETOF public.warehouses
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, public, app_private, pg_temp
AS $$
DECLARE
  v_tenant_id UUID := public.current_tenant_id();
  v_branch_id UUID := public.current_branch_id();
BEGIN
  IF v_tenant_id IS NULL
     OR v_branch_id IS NULL
     OR NOT public.has_current_branch_access(v_branch_id) THEN
    RAISE EXCEPTION 'Authorized branch context is required'
      USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
  SELECT warehouse.*
  FROM public.warehouses AS warehouse
  WHERE warehouse.tenant_id = v_tenant_id
    AND warehouse.branch_id = v_branch_id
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
  v_tenant_id UUID := public.current_tenant_id();
  v_actor_id UUID := public.current_user_id();
  v_branch_id UUID := public.current_branch_id();
  created_warehouse public.warehouses;
BEGIN
  IF v_tenant_id IS NULL
     OR v_actor_id IS NULL
     OR v_branch_id IS NULL
     OR NOT public.has_current_branch_access(v_branch_id)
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
    v_tenant_id, v_branch_id, upper(btrim(requested_code)),
    btrim(requested_name), v_actor_id
  )
  RETURNING * INTO created_warehouse;

  RETURN created_warehouse;
END;
$$;
