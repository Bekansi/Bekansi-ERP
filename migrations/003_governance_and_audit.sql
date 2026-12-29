CREATE TABLE IF NOT EXISTS audit_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE RESTRICT,
  actor_id UUID,
  action TEXT NOT NULL CHECK (length(btrim(action)) > 0),
  entity_name TEXT NOT NULL CHECK (length(btrim(entity_name)) > 0),
  entity_id TEXT NOT NULL CHECK (length(btrim(entity_id)) > 0),
  old_value JSONB,
  new_value JSONB,
  event_hash TEXT NOT NULL,
  previous_hash TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'audit_events_actor_tenant_fk'
  ) THEN
    ALTER TABLE audit_events
      ADD CONSTRAINT audit_events_actor_tenant_fk
      FOREIGN KEY (actor_id, tenant_id)
      REFERENCES users(id, tenant_id)
      ON DELETE RESTRICT;
  END IF;
END;
$$;

ALTER TABLE audit_events ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS tenant_isolation_audit_events ON audit_events;
CREATE POLICY tenant_isolation_audit_events ON audit_events
  FOR SELECT
  USING (tenant_id = current_tenant_id());

DROP POLICY IF EXISTS tenant_isolation_audit_events_insert ON audit_events;
CREATE POLICY tenant_isolation_audit_events_insert ON audit_events
  FOR INSERT
  WITH CHECK (tenant_id = current_tenant_id());

CREATE OR REPLACE FUNCTION prevent_audit_event_mutation()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'audit_events is append-only';
END;
$$;

DROP TRIGGER IF EXISTS audit_events_append_only_update ON audit_events;
CREATE TRIGGER audit_events_append_only_update
BEFORE UPDATE ON audit_events
FOR EACH ROW EXECUTE FUNCTION prevent_audit_event_mutation();

DROP TRIGGER IF EXISTS audit_events_append_only_delete ON audit_events;
CREATE TRIGGER audit_events_append_only_delete
BEFORE DELETE ON audit_events
FOR EACH ROW EXECUTE FUNCTION prevent_audit_event_mutation();

CREATE OR REPLACE FUNCTION set_audit_event_hash()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
  previous TEXT;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(NEW.tenant_id::text));

  SELECT event_hash
  INTO previous
  FROM audit_events
  WHERE tenant_id = NEW.tenant_id
  ORDER BY created_at DESC, id DESC
  LIMIT 1;

  NEW.previous_hash := previous;
  NEW.event_hash := encode(
    digest(
      concat_ws(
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
      ),
      'sha256'
    ),
    'hex'
  );
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS audit_events_hash_chain ON audit_events;
CREATE TRIGGER audit_events_hash_chain
BEFORE INSERT ON audit_events
FOR EACH ROW EXECUTE FUNCTION set_audit_event_hash();

CREATE OR REPLACE FUNCTION verify_audit_hash_chain(target_tenant_id UUID)
RETURNS BOOLEAN LANGUAGE plpgsql STABLE AS $$
DECLARE
  row_record RECORD;
  expected_previous TEXT;
  expected_hash TEXT;
  verified BOOLEAN := true;
BEGIN
  expected_previous := NULL;
  FOR row_record IN
    SELECT id, tenant_id, actor_id, action, entity_name, entity_id,
           old_value, new_value, event_hash, previous_hash, created_at
    FROM audit_events
    WHERE tenant_id = target_tenant_id
    ORDER BY created_at ASC, id ASC
  LOOP
    IF row_record.previous_hash IS DISTINCT FROM expected_previous THEN
      verified := false;
      EXIT;
    END IF;

    expected_hash := encode(
      digest(
        concat_ws(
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
        ),
        'sha256'
      ),
      'hex'
    );

    IF row_record.event_hash IS DISTINCT FROM expected_hash THEN
      verified := false;
      EXIT;
    END IF;

    expected_previous := row_record.event_hash;
  END LOOP;
  RETURN verified;
END;
$$;

CREATE INDEX IF NOT EXISTS audit_events_tenant_created_idx
  ON audit_events(tenant_id, created_at);
