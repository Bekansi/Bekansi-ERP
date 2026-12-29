INSERT INTO permissions(code, description)
VALUES
  ('approval.request', 'Submit an operation for independent approval'),
  ('approval.decide', 'Approve or reject operations submitted by another user'),
  ('operation.execute', 'Execute an approved, idempotent tenant operation')
ON CONFLICT (code) DO NOTHING;

CREATE TABLE approval_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE RESTRICT,
  branch_id UUID,
  operation_id UUID NOT NULL,
  entity_type TEXT NOT NULL CHECK (length(btrim(entity_type)) BETWEEN 1 AND 100),
  entity_id TEXT NOT NULL CHECK (length(btrim(entity_id)) BETWEEN 1 AND 200),
  action TEXT NOT NULL CHECK (length(btrim(action)) BETWEEN 1 AND 100),
  request_hash TEXT NOT NULL CHECK (request_hash ~ '^[0-9a-f]{64}$'),
  requested_by UUID NOT NULL,
  approved_by UUID,
  consumed_by UUID,
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'approved', 'rejected', 'consumed')),
  decision_note TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  decided_at TIMESTAMPTZ,
  consumed_at TIMESTAMPTZ,
  UNIQUE (tenant_id, operation_id),
  FOREIGN KEY (branch_id, tenant_id)
    REFERENCES branches(id, tenant_id) ON DELETE RESTRICT,
  FOREIGN KEY (requested_by, tenant_id)
    REFERENCES users(id, tenant_id) ON DELETE RESTRICT,
  FOREIGN KEY (approved_by, tenant_id)
    REFERENCES users(id, tenant_id) ON DELETE RESTRICT,
  FOREIGN KEY (consumed_by, tenant_id)
    REFERENCES users(id, tenant_id) ON DELETE RESTRICT,
  CHECK (approved_by IS NULL OR approved_by <> requested_by),
  CHECK (
    (status = 'pending' AND approved_by IS NULL AND decided_at IS NULL
      AND consumed_by IS NULL AND consumed_at IS NULL)
    OR (status IN ('approved', 'rejected') AND approved_by IS NOT NULL
      AND decided_at IS NOT NULL AND consumed_by IS NULL AND consumed_at IS NULL)
    OR (status = 'consumed' AND approved_by IS NOT NULL
      AND decided_at IS NOT NULL AND consumed_by IS NOT NULL
      AND consumed_at IS NOT NULL)
  )
);

CREATE INDEX approval_requests_pending_idx
  ON approval_requests(tenant_id, branch_id, created_at)
  WHERE status = 'pending';

ALTER TABLE approval_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON approval_requests FROM PUBLIC;

CREATE POLICY approval_requests_read ON approval_requests
  FOR SELECT
  USING (
    tenant_id = current_tenant_id()
    AND (
      requested_by = current_user_id()
      OR has_permission('approval.decide')
      OR has_permission('audit.read')
    )
  );

CREATE TABLE idempotency_operations (
  tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE RESTRICT,
  operation_key TEXT NOT NULL CHECK (length(btrim(operation_key)) BETWEEN 1 AND 200),
  request_hash TEXT NOT NULL CHECK (request_hash ~ '^[0-9a-f]{64}$'),
  actor_id UUID NOT NULL,
  status TEXT NOT NULL DEFAULT 'in_progress'
    CHECK (status IN ('in_progress', 'completed')),
  result JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  completed_at TIMESTAMPTZ,
  PRIMARY KEY (tenant_id, operation_key),
  FOREIGN KEY (actor_id, tenant_id)
    REFERENCES users(id, tenant_id) ON DELETE RESTRICT,
  CHECK (
    (status = 'in_progress' AND result IS NULL AND completed_at IS NULL)
    OR (status = 'completed' AND result IS NOT NULL AND completed_at IS NOT NULL)
  )
);

ALTER TABLE idempotency_operations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON idempotency_operations FROM PUBLIC;

CREATE OR REPLACE FUNCTION submit_approval(
  target_branch_id UUID,
  target_operation_id UUID,
  target_entity_type TEXT,
  target_entity_id TEXT,
  target_action TEXT,
  target_request_hash TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_tenant_id UUID := public.current_tenant_id();
  v_actor_id UUID := public.current_user_id();
  approval_id UUID;
BEGIN
  IF v_tenant_id IS NULL OR v_actor_id IS NULL
     OR NOT public.has_permission('approval.request') THEN
    RAISE EXCEPTION 'Operation approval request is not authorized'
      USING ERRCODE = '42501';
  END IF;
  IF target_branch_id IS NOT NULL
     AND NOT public.has_current_branch_access(target_branch_id) THEN
    RAISE EXCEPTION 'Operation branch is not authorized'
      USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.approval_requests (
    tenant_id, branch_id, operation_id, entity_type, entity_id,
    action, request_hash, requested_by
  )
  VALUES (
    v_tenant_id, target_branch_id, target_operation_id, target_entity_type,
    target_entity_id, target_action, lower(target_request_hash), v_actor_id
  )
  RETURNING id INTO approval_id;
  RETURN approval_id;
END;
$$;

CREATE OR REPLACE FUNCTION decide_approval(
  target_approval_id UUID,
  should_approve BOOLEAN,
  decision_reason TEXT DEFAULT NULL
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_tenant_id UUID := public.current_tenant_id();
  v_actor_id UUID := public.current_user_id();
  request_row public.approval_requests%ROWTYPE;
  next_status TEXT;
BEGIN
  IF v_tenant_id IS NULL OR v_actor_id IS NULL
     OR NOT public.has_permission('approval.decide') THEN
    RAISE EXCEPTION 'Operation approval decision is not authorized'
      USING ERRCODE = '42501';
  END IF;

  SELECT approval.* INTO request_row
  FROM public.approval_requests AS approval
  WHERE approval.id = target_approval_id
    AND approval.tenant_id = v_tenant_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Approval request was not found'
      USING ERRCODE = 'P0002';
  END IF;
  IF request_row.status <> 'pending'
     OR request_row.requested_by = v_actor_id THEN
    RAISE EXCEPTION 'Approval requires a different authorized user and pending state'
      USING ERRCODE = '42501';
  END IF;
  IF request_row.branch_id IS NOT NULL
     AND NOT public.has_current_branch_access(request_row.branch_id) THEN
    RAISE EXCEPTION 'Approval branch is not authorized'
      USING ERRCODE = '42501';
  END IF;

  next_status := CASE WHEN should_approve THEN 'approved' ELSE 'rejected' END;
  UPDATE public.approval_requests AS approval
  SET status = next_status,
      approved_by = v_actor_id,
      decided_at = clock_timestamp(),
      decision_note = NULLIF(btrim(decision_reason), '')
  WHERE approval.id = request_row.id
    AND approval.tenant_id = request_row.tenant_id;
  RETURN next_status;
END;
$$;

CREATE OR REPLACE FUNCTION consume_approval(
  target_approval_id UUID,
  target_operation_id UUID,
  target_entity_type TEXT,
  target_entity_id TEXT,
  target_action TEXT,
  target_request_hash TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_tenant_id UUID := public.current_tenant_id();
  v_actor_id UUID := public.current_user_id();
  request_row public.approval_requests%ROWTYPE;
BEGIN
  IF v_tenant_id IS NULL OR v_actor_id IS NULL
     OR NOT public.has_permission('operation.execute') THEN
    RAISE EXCEPTION 'Operation execution is not authorized'
      USING ERRCODE = '42501';
  END IF;

  SELECT approval.* INTO request_row
  FROM public.approval_requests AS approval
  WHERE approval.id = target_approval_id
    AND approval.tenant_id = v_tenant_id
  FOR UPDATE;
  IF NOT FOUND
     OR request_row.status <> 'approved'
     OR request_row.operation_id <> target_operation_id
     OR request_row.entity_type <> target_entity_type
     OR request_row.entity_id <> target_entity_id
     OR request_row.action <> target_action
     OR request_row.request_hash <> lower(target_request_hash)
     OR (request_row.branch_id IS NOT NULL
       AND NOT public.has_current_branch_access(request_row.branch_id)) THEN
    RAISE EXCEPTION 'Approved operation does not match or is not available'
      USING ERRCODE = '42501';
  END IF;
  IF request_row.requested_by <> v_actor_id THEN
    RAISE EXCEPTION 'Only the submitting user may consume the approved operation'
      USING ERRCODE = '42501';
  END IF;

  UPDATE public.approval_requests AS approval
  SET status = 'consumed',
      consumed_by = v_actor_id,
      consumed_at = clock_timestamp()
  WHERE approval.id = request_row.id AND approval.status = 'approved';
  RETURN FOUND;
END;
$$;

CREATE OR REPLACE FUNCTION claim_idempotency_operation(
  target_operation_key TEXT,
  target_request_hash TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_tenant_id UUID := public.current_tenant_id();
  v_actor_id UUID := public.current_user_id();
  operation_row public.idempotency_operations%ROWTYPE;
BEGIN
  IF v_tenant_id IS NULL OR v_actor_id IS NULL
     OR NOT public.has_permission('operation.execute') THEN
    RAISE EXCEPTION 'Operation execution is not authorized'
      USING ERRCODE = '42501';
  END IF;
  IF length(btrim(target_operation_key)) NOT BETWEEN 1 AND 200
     OR lower(target_request_hash) !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'Invalid idempotency key or request hash'
      USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.idempotency_operations (
    tenant_id, operation_key, request_hash, actor_id
  )
  VALUES (v_tenant_id, target_operation_key, lower(target_request_hash), v_actor_id)
  ON CONFLICT DO NOTHING;
  IF FOUND THEN
    RETURN jsonb_build_object('status', 'claimed');
  END IF;

  SELECT * INTO operation_row
  FROM public.idempotency_operations AS existing
  WHERE existing.tenant_id = v_tenant_id
    AND existing.operation_key = target_operation_key
  FOR UPDATE;
  IF operation_row.request_hash <> lower(target_request_hash) THEN
    RAISE EXCEPTION 'Idempotency key was reused with a different request'
      USING ERRCODE = '22023';
  END IF;
  IF operation_row.actor_id <> v_actor_id THEN
    RAISE EXCEPTION 'Idempotency key belongs to a different user'
      USING ERRCODE = '42501';
  END IF;
  IF operation_row.status = 'completed' THEN
    RETURN jsonb_build_object('status', 'replay', 'result', operation_row.result);
  END IF;
  RAISE EXCEPTION 'Idempotency operation is already in progress'
    USING ERRCODE = '23505';
END;
$$;

CREATE OR REPLACE FUNCTION complete_idempotency_operation(
  target_operation_key TEXT,
  target_request_hash TEXT,
  operation_result JSONB
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
  v_tenant_id UUID := public.current_tenant_id();
  v_actor_id UUID := public.current_user_id();
BEGIN
  IF v_tenant_id IS NULL OR v_actor_id IS NULL
     OR NOT public.has_permission('operation.execute') THEN
    RAISE EXCEPTION 'Operation execution is not authorized'
      USING ERRCODE = '42501';
  END IF;
  UPDATE public.idempotency_operations AS operation
  SET status = 'completed',
      result = operation_result,
      completed_at = clock_timestamp()
  WHERE operation.tenant_id = v_tenant_id
    AND operation.operation_key = target_operation_key
    AND operation.request_hash = lower(target_request_hash)
    AND operation.actor_id = v_actor_id
    AND operation.status = 'in_progress';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Idempotency operation cannot be completed'
      USING ERRCODE = '42501';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION submit_approval(UUID, UUID, TEXT, TEXT, TEXT, TEXT)
  FROM PUBLIC;
REVOKE ALL ON FUNCTION decide_approval(UUID, BOOLEAN, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION consume_approval(UUID, UUID, TEXT, TEXT, TEXT, TEXT)
  FROM PUBLIC;
REVOKE ALL ON FUNCTION claim_idempotency_operation(TEXT, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION complete_idempotency_operation(TEXT, TEXT, JSONB)
  FROM PUBLIC;

GRANT EXECUTE ON FUNCTION submit_approval(UUID, UUID, TEXT, TEXT, TEXT, TEXT)
  TO bekansi_runtime;
GRANT EXECUTE ON FUNCTION decide_approval(UUID, BOOLEAN, TEXT)
  TO bekansi_runtime;
GRANT EXECUTE ON FUNCTION consume_approval(UUID, UUID, TEXT, TEXT, TEXT, TEXT)
  TO bekansi_runtime;
GRANT EXECUTE ON FUNCTION claim_idempotency_operation(TEXT, TEXT)
  TO bekansi_runtime;
GRANT EXECUTE ON FUNCTION complete_idempotency_operation(TEXT, TEXT, JSONB)
  TO bekansi_runtime;

DO $$
DECLARE
  table_name TEXT;
BEGIN
  FOREACH table_name IN ARRAY ARRAY['approval_requests']
  LOOP
    EXECUTE format(
      'CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON public.%I '
      'FOR EACH ROW EXECUTE FUNCTION public.append_row_audit_event()',
      table_name || '_append_audit',
      table_name
    );
  END LOOP;
END;
$$;
