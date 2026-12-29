DROP POLICY IF EXISTS tenant_isolation_audit_events_insert ON audit_events;
CREATE POLICY tenant_isolation_audit_events_insert ON audit_events
  FOR INSERT
  WITH CHECK (
    tenant_id = current_tenant_id()
    AND actor_id IS NOT NULL
    AND actor_id = current_user_id()
  );
