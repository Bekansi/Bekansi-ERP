CREATE OR REPLACE FUNCTION app_private.verified_tenant_context()
RETURNS JSONB
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, public, app_private, pg_temp
AS $$
DECLARE
  payload TEXT;
  supplied_signature TEXT;
  expected_signature TEXT;
  signing_secret BYTEA;
  context JSONB;
  expires_at BIGINT;
BEGIN
  payload := NULLIF(current_setting('app.tenant_context', true), '');
  supplied_signature := NULLIF(
    current_setting('app.tenant_context_signature', true),
    ''
  );
  IF payload IS NULL OR length(payload) > 2048
     OR supplied_signature !~ '^[0-9a-f]{64}$' THEN
    RETURN NULL;
  END IF;

  SELECT secret INTO signing_secret
  FROM app_private.tenant_context_keys
  WHERE key_name = 'active';
  IF signing_secret IS NULL THEN
    RETURN NULL;
  END IF;

  expected_signature := encode(
    public.hmac(convert_to(payload, 'UTF8'), signing_secret, 'sha256'),
    'hex'
  );
  IF expected_signature <> supplied_signature THEN
    RETURN NULL;
  END IF;

  context := payload::JSONB;
  IF jsonb_typeof(context) <> 'object'
     OR context ->> 'sub' IS NULL
     OR context ->> 'tenant_id' IS NULL
     OR context ->> 'request_id' IS NULL
     OR context ->> 'exp' IS NULL
     OR context ->> 'tenant_id' !~
       '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
     OR context ->> 'request_id' !~
       '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
     OR context ->> 'exp' !~ '^[0-9]{1,12}$' THEN
    RETURN NULL;
  END IF;

  PERFORM (context ->> 'tenant_id')::UUID;
  PERFORM (context ->> 'sub')::UUID;
  PERFORM (context ->> 'request_id')::UUID;
  expires_at := (context ->> 'exp')::BIGINT;
  IF expires_at <= floor(extract(epoch FROM clock_timestamp()))
     OR expires_at > floor(extract(epoch FROM clock_timestamp())) + 90 THEN
    RETURN NULL;
  END IF;

  IF context ->> 'branch_id' IS NOT NULL THEN
    IF context ->> 'branch_id' !~
      '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' THEN
      RETURN NULL;
    END IF;
    PERFORM (context ->> 'branch_id')::UUID;
  END IF;

  RETURN context;
EXCEPTION
  WHEN invalid_text_representation OR invalid_parameter_value
       OR numeric_value_out_of_range THEN
    RETURN NULL;
END;
$$;
