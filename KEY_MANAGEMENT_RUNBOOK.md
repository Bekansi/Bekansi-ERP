# Key Management Runbook

**Status: DOCUMENTED, NOT EXECUTED. Phase 1 remains NOT ACCEPTED.**

No live provider, production secret manager, or production credential was
available. Do not copy test fixture values into a shared or production
environment.

## Current key model

- `SUPABASE_URL` selects the expected JWT issuer and JWKS endpoint.
- If `SUPABASE_JWT_SECRET` is configured, the server validates HS256 tokens;
  otherwise it validates the provider's ES256/RS256 JWKS keys.
- `TENANT_CONTEXT_SIGNING_KEY` is a server-only, hex-encoded key of at least
  32 bytes.
- The database stores one key in `app_private.tenant_context_keys` under the
  key name `active`. There is no overlapping-key rotation window or key ID in
  the signed request context.
- The signed database context is short-lived. Replacing the key invalidates
  active contexts; a mixed-version rolling rotation is not supported.
- `SUPABASE_SERVICE_ROLE_KEY` is present as a blank example variable but is not
  consumed by the current application source.

## Provisioning requirements

1. Obtain owner approval and use an organization-approved secret manager.
2. Generate a cryptographically random secret there; never use the deterministic
   fixture key.
3. Keep provider URL, signing secret, and database connection string server
   side. Do not place values in source, shell history, command arguments, logs,
   screenshots, or reports.
4. Configure the matching application and database values through the approved
   secret-delivery mechanism and verify the database key is at least 32 bytes.
5. Test missing/invalid configuration and authorized/unauthorized sessions in
   a disposable environment before any shared use.

No provisioned values or external provider calls are part of this runbook.

## Current single-key rotation procedure

This procedure requires a planned maintenance window because there is no
dual-key support:

1. Obtain owner/DBA approval, schedule downtime, and stop accepting new API
   traffic and background work.
2. Confirm the currently deployed application and database key versions from
   the approved secret manager without printing their values.
3. Generate and store the replacement key in the secret manager.
4. With application traffic still paused, update the database's active key and
   the server-side `TENANT_CONTEXT_SIGNING_KEY` to the matching replacement.
   Never paste the value into a logged SQL command or source file.
5. Restart the service and run the authenticated session plus warehouse API
   smoke tests. Verify the app remains least-privileged and audit events
   continue to validate.
6. If verification fails, keep traffic paused and restore the previous matching
   key in both stores before restarting. Do not leave app and database keys
   mismatched.
7. Record rotation metadata (operator, timestamp, change reference, key
   version—not key material) in the approved operational audit system.

This procedure is NOT TESTED. Do not execute it until the owner selects the
secret manager and approves the database administration path. The current local
loopback `trust` authentication is not an acceptable shared-environment
administrative channel.

## Token revocation and database credentials

JWT verification currently checks signature, issuer, audience, role, subject,
and expiry. Per-token revocation has not been implemented or verified against
a live provider. Provider-side signing-key/JWKS revocation behavior is also
NOT VERIFIED. Do not claim immediate token revocation until the chosen provider
and application behavior are tested.

Database credential rotation, login-role replacement, and emergency
revocation require an owner-approved DBA procedure and are NOT IMPLEMENTED as
an automated workflow. The application role must continue to inherit only
`bekansi_runtime`; it must never gain `BYPASSRLS`, `CREATEDB`, `CREATEROLE`, or
superuser privileges.

## Readiness

| Item | Status |
|---|---|
| Secret variables documented without values | PASS |
| Live provider configuration | NOT VERIFIED |
| Runtime signing-key provisioning | BLOCKED |
| Overlap/zero-downtime key rotation | NOT IMPLEMENTED |
| Emergency recovery procedure exercised | NOT RUN |
| Token revocation behavior | NOT VERIFIED |
| Production database credential rotation | NOT IMPLEMENTED |
