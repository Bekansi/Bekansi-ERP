# BEKANSI FURNITURE ERP - Security Architecture

## Authentication

Supabase Auth is the planned external provider. The server-only verifier
validates bearer JWT signatures from the provider JWKS (or a server-only
HS256 secret), issuer, audience, expiry, authenticated role, and UUID subject.
No provider is configured or connected in this workspace; cryptographic
integration tests use a local JWKS fixture only.

## Authorization

- Tenant and branch request headers are selectors, not authority. The database
  resolves the verified JWT subject to an active tenant user and validates
  explicit user-to-branch membership.
- A server-only DAL signs a short-lived transaction-local context with HMAC;
  PostgreSQL verifies it before `current_tenant_id()`,
  `current_user_id()`, or `current_branch_id()` returns an identity.
- The runtime login role inherits a non-login least-privilege role. It has no
  direct business-table writes; server-side API/DAL authorization and RLS are
  both required.
- RBAC permissions remain separate; platform tenant-management permission
  does not grant `approval.decide`.
- Generic maker-checker and idempotency functions are available, but no
  business posting route currently consumes them.
- Warehouse master-data API requests use the same bearer/JWT verification,
  signed tenant/branch transaction context, and database permission checks.
  The runtime role executes guarded functions and has no direct warehouse
  table privileges.

## Audit

Core company, branch, role, user, role-assignment, branch-membership, and
approval-request writes create transaction-coupled append-only events. Events
include tenant, actor, branch, request, transaction, and database-principal
metadata and are hash-chained. Database owners/superusers can still disable
triggers or alter history; external immutable export and operational access
controls remain necessary.

## Secrets

No secrets are committed. `.env.example` contains variable names only.
Provider URL, optional server-only JWT secret, and database-context signing
key are documented as blank environment entries; no provider or runtime key
is provisioned in this workspace.

## External Access

Production systems, paid services, public integrations, Supabase projects,
financial posting, and real records require separate authorization.
