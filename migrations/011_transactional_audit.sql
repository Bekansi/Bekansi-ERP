ALTER TABLE audit_events
  ADD COLUMN branch_id UUID,
  ADD COLUMN request_id UUID,
  ADD COLUMN transaction_id TEXT;

INSERT INTO permissions(code, description)
VALUES ('audit.read', 'Read tenant audit events and verify their integrity')
ON CONFLICT (code) DO NOTHING;

DROP POLICY IF EXISTS tenant_isolation_audit_events ON audit_events;
CREATE POLICY tenant_isolation_audit_events ON audit_events
  FOR SELECT
  USING (
    tenant_id = current_tenant_id()
    AND has_permission('audit.read')
  );

CREATE OR REPLACE FUNCTION set_audit_event_hash()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  previous TEXT;
  next_event_order BIGINT;
  hash_payload TEXT;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(NEW.tenant_id::text));
  next_event_order := nextval('public.audit_events_event_order_seq');

  SELECT events.event_hash
  INTO previous
  FROM public.audit_events AS events
  JOIN public.audit_event_order AS event_order
    ON event_order.event_id = events.id
  WHERE events.tenant_id = NEW.tenant_id
  ORDER BY event_order.event_order DESC
  LIMIT 1;

  NEW.previous_hash := previous;
  hash_payload := concat_ws(
    '|',
    coalesce(previous, ''),
    NEW.tenant_id::text,
    NEW.actor_id::text,
    NEW.action,
    NEW.entity_name,
    NEW.entity_id,
    coalesce(NEW.old_value::text, ''),
    coalesce(NEW.new_value::text, ''),
    NEW.created_at::text
  );
  IF NEW.branch_id IS NOT NULL
     OR NEW.request_id IS NOT NULL
     OR NEW.transaction_id IS NOT NULL THEN
    hash_payload := hash_payload || '|' ||
      coalesce(NEW.branch_id::text, '') || '|' ||
      coalesce(NEW.request_id::text, '') || '|' ||
      coalesce(NEW.transaction_id, '');
  END IF;
  NEW.event_hash := encode(digest(hash_payload, 'sha256'), 'hex');

  INSERT INTO public.audit_event_order (event_id, tenant_id, event_order)
  VALUES (NEW.id, NEW.tenant_id, next_event_order);

  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION verify_audit_hash_chain(target_tenant_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  row_record RECORD;
  expected_previous TEXT;
  expected_hash TEXT;
  hash_payload TEXT;
BEGIN
  IF current_tenant_id() IS DISTINCT FROM target_tenant_id
     AND NOT EXISTS (
       SELECT 1
       FROM pg_roles
       WHERE rolname = current_user
         AND (rolsuper OR rolbypassrls)
     ) THEN
    RETURN false;
  END IF;
     IF current_tenant_id() = target_tenant_id
        AND NOT has_permission('audit.read') THEN
       RETURN false;
     END IF;

  expected_previous := NULL;
  FOR row_record IN
    SELECT events.tenant_id, events.actor_id, events.action,
           events.entity_name, events.entity_id, events.old_value,
           events.new_value, events.event_hash, events.previous_hash,
           events.created_at, events.branch_id, events.request_id,
           events.transaction_id
    FROM public.audit_events AS events
    JOIN public.audit_event_order AS event_order
      ON event_order.event_id = events.id
    WHERE events.tenant_id = target_tenant_id
    ORDER BY event_order.event_order ASC
  LOOP
    IF row_record.previous_hash IS DISTINCT FROM expected_previous THEN
      RETURN false;
    END IF;

    hash_payload := concat_ws(
      '|',
      coalesce(expected_previous, ''),
      row_record.tenant_id::text,
      row_record.actor_id::text,
      row_record.action,
      row_record.entity_name,
      row_record.entity_id,
      coalesce(row_record.old_value::text, ''),
      coalesce(row_record.new_value::text, ''),
      row_record.created_at::text
    );
    IF row_record.branch_id IS NOT NULL
       OR row_record.request_id IS NOT NULL
       OR row_record.transaction_id IS NOT NULL THEN
      hash_payload := hash_payload || '|' ||
        coalesce(row_record.branch_id::text, '') || '|' ||
        coalesce(row_record.request_id::text, '') || '|' ||
        coalesce(row_record.transaction_id, '');
    END IF;
    expected_hash := encode(digest(hash_payload, 'sha256'), 'hex');

    IF row_record.event_hash IS DISTINCT FROM expected_hash THEN
      RETURN false;
    END IF;
    expected_previous := row_record.event_hash;
  END LOOP;
  RETURN true;
END;
$$;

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

  actor_id := public.current_user_id();
  tenant_id := public.current_tenant_id();
  IF TG_TABLE_NAME = 'role_permissions' THEN
    SELECT r.tenant_id INTO tenant_id
    FROM public.roles AS r
    WHERE r.id = (row_record ->> 'role_id')::UUID;
  ELSE
    tenant_id := NULLIF(row_record ->> 'tenant_id', '')::UUID;
  END IF;

  IF actor_id IS NULL
     OR tenant_id IS NULL
     OR tenant_id IS DISTINCT FROM public.current_tenant_id() THEN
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
      row_record ->> 'role_id', row_record ->> 'permission_id'), ''),
    'unknown'
  );

  INSERT INTO public.audit_events (
    tenant_id, actor_id, action, entity_name, entity_id,
    old_value, new_value, branch_id, request_id, transaction_id,
    event_hash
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
    ''
  );

  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$$;

DO $$
DECLARE
  table_name TEXT;
BEGIN
  FOREACH table_name IN ARRAY ARRAY[
    'companies',
    'branches',
    'roles',
    'users',
    'user_roles',
    'role_permissions',
    'user_branch_access'
  ]
  LOOP
    EXECUTE format(
      'DROP TRIGGER IF EXISTS %I ON public.%I',
      table_name || '_append_audit',
      table_name
    );
    EXECUTE format(
      'CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON public.%I '
      'FOR EACH ROW EXECUTE FUNCTION public.append_row_audit_event()',
      table_name || '_append_audit',
      table_name
    );
  END LOOP;
END;
$$;

REVOKE ALL ON FUNCTION append_row_audit_event() FROM PUBLIC;
