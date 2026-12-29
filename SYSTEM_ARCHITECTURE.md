# BEKANSI FURNITURE ERP - System Architecture

## Architectural Principle

The system uses one PostgreSQL database, one server-side business-rules layer,
one RBAC model, one approval engine, and one append-only audit system. Web,
Android, and desktop clients use the same API contracts.

## Current Implementation Stage

- Next.js 16 web foundation.
- PostgreSQL foundation migrations.
- Tenant, company, branch, role, user, assignment, and audit entities.
- No live Supabase or production service integration.
- No invented business or financial data.

## Target Structure

- `apps/web`: Next.js web application.
- `apps/android`: Flutter application.
- `apps/desktop`: Tauri application.
- `packages/shared-types`: Cross-platform contracts.
- `packages/validation`: Shared input validation.
- `packages/api-client`: Shared API client.
- `packages/business-rules`: Reusable domain invariants.
- `packages/permissions`: Permission and role definitions.
- `packages/localization`: English, Amharic, and Afaan Oromoo resources.
- `services/*`: Server-side domain services.
- `database/migrations`: PostgreSQL migrations.
- `database/tests`: Database security and integrity tests.
- `docs/*`: Architecture and operational documentation.
- `infrastructure/development|staging|production`: Environment-specific setup.

## Runtime Boundaries

Frontend code may collect and display data but may not authorize or post
business transactions. Domain services verify authorization and execute
transactions atomically. PostgreSQL RLS provides a database boundary.

## Trust Boundaries

- Public clients are untrusted.
- Service credentials are server-only.
- Platform administrators do not receive business approval authority.
- AI actions remain drafts until an authorized human approves them.
- External integrations remain disabled until configured and authorized.
