CREATE POLICY audit_event_order_tenant_select
ON audit_event_order
FOR SELECT
USING (tenant_id = current_tenant_id());

GRANT SELECT ON audit_event_order TO PUBLIC;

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
BEGIN
  expected_previous := NULL;
  FOR row_record IN
    SELECT events.tenant_id, events.actor_id, events.action,
           events.entity_name, events.entity_id, events.old_value,
           events.new_value, events.event_hash, events.previous_hash,
           events.created_at
    FROM public.audit_events AS events
    JOIN public.audit_event_order AS event_order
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
