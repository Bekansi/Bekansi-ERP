DO $$
DECLARE
  tenant_record RECORD;
BEGIN
  FOR tenant_record IN
    SELECT DISTINCT tenant_id
    FROM audit_events
  LOOP
    IF NOT verify_audit_hash_chain(tenant_record.tenant_id) THEN
      RAISE EXCEPTION
        'Existing audit chain is invalid for tenant %; stop and investigate before migration',
        tenant_record.tenant_id;
    END IF;
  END LOOP;
END;
$$;

CREATE SEQUENCE audit_events_event_order_seq;

CREATE TABLE audit_event_order (
  event_id UUID PRIMARY KEY
    REFERENCES audit_events(id) ON DELETE RESTRICT
    DEFERRABLE INITIALLY DEFERRED,
  tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE RESTRICT,
  event_order BIGINT NOT NULL,
  CONSTRAINT audit_event_order_tenant_order_unique
    UNIQUE (tenant_id, event_order)
);

ALTER TABLE audit_event_order ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON audit_event_order FROM PUBLIC;
REVOKE ALL ON SEQUENCE audit_events_event_order_seq FROM PUBLIC;

CREATE TRIGGER audit_event_order_append_only_update
BEFORE UPDATE ON audit_event_order
FOR EACH ROW EXECUTE FUNCTION prevent_audit_event_mutation();

CREATE TRIGGER audit_event_order_append_only_delete
BEFORE DELETE ON audit_event_order
FOR EACH ROW EXECUTE FUNCTION prevent_audit_event_mutation();

INSERT INTO audit_event_order (event_id, tenant_id, event_order)
SELECT id, tenant_id,
       row_number() OVER (
         PARTITION BY tenant_id
         ORDER BY created_at, id
       )
FROM audit_events;

SELECT setval(
  'audit_events_event_order_seq',
  coalesce((SELECT max(event_order) FROM audit_event_order), 0) + 1,
  false
);

CREATE OR REPLACE FUNCTION set_audit_event_hash()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  previous TEXT;
  next_event_order BIGINT;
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

  INSERT INTO public.audit_event_order (event_id, tenant_id, event_order)
  VALUES (NEW.id, NEW.tenant_id, next_event_order);

  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION verify_audit_hash_chain(target_tenant_id UUID)
RETURNS BOOLEAN LANGUAGE plpgsql STABLE AS $$
DECLARE
  row_record RECORD;
  expected_previous TEXT;
  expected_hash TEXT;
BEGIN
  expected_previous := NULL;
  FOR row_record IN
    SELECT events.tenant_id, events.actor_id, events.action,
           events.entity_name, events.entity_id, events.old_value,
           events.new_value, events.event_hash, events.previous_hash,
           events.created_at
    FROM audit_events AS events
    JOIN audit_event_order AS event_order
      ON event_order.event_id = events.id
    WHERE events.tenant_id = target_tenant_id
    ORDER BY event_order.event_order ASC
  LOOP
    IF row_record.previous_hash IS DISTINCT FROM expected_previous THEN
      RETURN false;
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
      RETURN false;
    END IF;
    expected_previous := row_record.event_hash;
  END LOOP;
  RETURN true;
END;
$$;
