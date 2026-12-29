\echo '=== Table-owner append-only trigger checks ==='
DO $$
BEGIN
  BEGIN
    UPDATE audit_events
    SET action = 'owner_tamper'
    WHERE tenant_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
    RAISE EXCEPTION 'FAIL: table owner UPDATE changed audit rows';
  EXCEPTION
    WHEN raise_exception THEN
      IF SQLERRM <> 'audit_events is append-only' THEN
        RAISE;
      END IF;
      RAISE NOTICE 'PASS: append-only trigger rejected table-owner UPDATE';
  END;
END;
$$;

DO $$
BEGIN
  BEGIN
    DELETE FROM audit_events
    WHERE tenant_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
    RAISE EXCEPTION 'FAIL: table owner DELETE changed audit rows';
  EXCEPTION
    WHEN raise_exception THEN
      IF SQLERRM <> 'audit_events is append-only' THEN
        RAISE;
      END IF;
      RAISE NOTICE 'PASS: append-only trigger rejected table-owner DELETE';
  END;
END;
$$;
