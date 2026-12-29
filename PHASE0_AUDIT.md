# BEKANSI FURNITURE ERP - Phase 0 Technical Audit

**Audit date:** 24 December 2026
**Status:** Initial discovery complete; implementation not started

## 1. Confirmed Facts

- The designated workspace, `C:\Users\PaPa\Desktop\Bekansi ERP`, contains only a VS Code extension recommendation file.
- It is not currently a Git repository.
- Git, PostgreSQL server/client, and Docker are not available in the audited environment.
- Node.js is available through `C:\Program Files\nodejs\node.exe`; npm is available through `npm.cmd`.
- Existing BEKANSI-related folders exist under `C:\Users\PaPa\Desktop\Bekansi`.
- A separate ILILI ERP frontend exists under `C:\Users\PaPa\Desktop\ILILI-ERP`.
- The existing BEKANSI applications are duplicated across multiple folders and must not be treated as a single verified implementation.
- The BEKANSI furniture project contains an Android application and a Supabase/PostgreSQL migration.
- The existing furniture migration defines customer profiles, roles, categories, products, variations, orders, order items, custom requests, consultations, audit logs, and limited RLS policies.
- The existing BEKANSI AI sales backend contains Express routes, CRM modules, AI service modules, pricing modules, migration scripts, and Node test files.
- The ILILI ERP frontend contains route definitions for dashboard, POS, accounting, inventory, manufacturing, procurement, HR/payroll, CRM, reports, sales, orders, and design projects.
- The ILILI frontend uses a Base44 SDK and is not an independent, verified ERP backend.
- No live Supabase project, PostgreSQL database, or production service is verified in this workspace.
- No external deployment, production database modification, real transaction, or publication is authorized.

## 2. Verified Implementation Evidence

- `bekansi-furniture/supabase/migrations/20261015000000_bekansi_schema.sql` is a real PostgreSQL migration candidate.
- The migration uses UUID identifiers and creates RLS in part, but it is a commerce/catalog schema rather than a complete ERP schema.
- `remix_-bekansi-ai-sales/backend/tests/auth.test.js` contains two Node unit tests for JWT claims and static role hierarchy validation.
- The backend test suite could not execute because `jsonwebtoken` was not installed in the audited copy.
- A dependency restoration attempt was started from the existing backend package, but it did not complete within the available 240-second validation window and was stopped. The test subsequently still failed because `jsonwebtoken` remained unavailable.
- The ILILI Vite build started but did not complete within the available 120-second validation window and was stopped. It also reported that `VITE_BASE44_APP_BASE_URL` was unset.
- `package.json` files exist for the existing ILILI frontend and BEKANSI backend, but no authoritative migration sequence or root project exists in the designated ERP workspace.

## 3. Unverified Claims

- The claims of 146/146 or 152/152 passing tests cannot be verified from the current workspace evidence.
- It is unverified whether the existing migration has been applied to a real database.
- It is unverified whether an existing Supabase project exists or is functioning.
- It is unverified whether the duplicated BEKANSI folders contain identical or divergent code.
- It is unverified whether existing route pages perform real database operations rather than using external/placeholder services.
- It is unverified whether existing Android or desktop builds are runnable or contain the same shared backend.
- A production-ready status or commercial SaaS readiness status is not verified.

## 4. Missing Components

- No initialized ERP source repository in `Bekansi ERP`.
- No complete 20-module database migration set.
- No normalized ERP tenancy/identity/RBAC foundation.
- No verified accounting ledger implementation.
- No verified posting engine, reversal engine, period closing, or reconciliation.
- No verified manufacturing, BOM, work order, actual costing, and quality implementation.
- No verified procurement, warehouse, FIFO/weighted-average inventory, or stock reservation engine.
- No verified approval workflow engine with immutable history and maker-checker controls.
- No verified Flutter Android application or Tauri desktop application.
- No automated database migration test environment.
- No database-backed cross-tenant adversarial test suite.
- No CI workflow.
- No environment templates for the complete ERP stack.
- No API, module, security, backup, or deployment documentation.

## 5. Architecture Decisions for the New ERP Workspace

1. Treat `Bekansi ERP` as the new authoritative implementation workspace.
2. Keep the existing BEKANSI website, AI sales app, Android app, ILILI ERP frontend, and any other folder separate until a deliberate migration decision is approved.
3. Use an API-first monorepo or clearly separated web, API, mobile, and desktop packages with one authoritative PostgreSQL database.
4. Use explicit tenant and company identifiers on tenant-owned records.
5. Use PostgreSQL RLS plus server-side authorization; RLS alone must not be relied on for application authorization.
6. Build accounting and stock transactions with database constraints and atomic operations.
7. Use append-only audit events and hash-chain integrity verification.
8. Keep AI actions draft-only until separate authorization.
9. Do not copy hard-coded demo or opening financial data into production.

## 6. Technical Risks

- **High:** The workspace has no database runtime or source-control executable, preventing migration and version verification locally.
- **High:** Existing folders contain overlapping implementations that could be confused or overwritten.
- **High:** Existing RLS implementation is not sufficient evidence of cross-tenant isolation.
- **High:** Existing accounting and inventory functionality is not established by frontend presence alone.
- **High:** No secrets, Supabase credentials, or environment configuration should be invented or copied.
- **Medium:** Ethiopian statutory payroll rules and tax settings require authoritative current verification.
- **Medium:** BEKANSI legal ownership and independent approver arrangements remain unresolved; no assumptions may be made.
- **Medium:** The public catalog price publication rule requires an owner and independently designated manager approval.

## 7. Legal and Governance Dependencies

- Legal registration and ownership status remain pending verification.
- The independent second price approver is not identified.
- Payroll statutory rules must be validated against current Ethiopian requirements before implementation is declared compliant.
- Any production, external integration, publication, legal filing, or real transaction requires separate authorization.

## 8. Recommended Implementation Sequence

### Phase 1 - Database and Enterprise Foundation

1. Initialize the ERP workspace and source-control repository.
2. Establish local test database tooling without using production services.
3. Create migration tooling and reconcile the existing migration into a clean audit trail.
4. Implement core tenancy, companies, branches, warehouses, departments, and configuration.
5. Implement identity and RBAC entities with server-side guards.
6. Add RLS policies and adversarial cross-tenant tests.
7. Add append-only audit event foundation.
8. Add migration rollback and test execution documentation.
9. Define acceptance evidence and stop at the Phase 1 approval gate.

## 9. Phase 1 Acceptance Criteria

- A clean, reproducible migration runs locally.
- Tenant, company, branch, warehouse, department, and organization data are isolated.
- Direct and manipulated cross-tenant access is rejected.
- Audit events are append-only for the implemented foundation.
- Server-side authorization is tested independently of frontend behavior.
- Known limitations are documented.
- No real Supabase project or production infrastructure is changed.

## 10. Approval Gate

Before Phase 1 implementation, approval is required for:

- The repository structure and technology baseline.
- The database migration strategy.
- Reconciliation of existing local work into the new workspace.
- Local tooling installation and database test environment.
- Any external service or production-system access.

## 11. Phase 1 Local Progress

The Phase 1 approval gate was granted for local implementation.

Added:

- Next.js and TypeScript workspace structure.
- Core tenant, company, and branch migration.
- Identity and RBAC migration.
- Tenant RLS policies.
- Append-only audit event migration.
- Three local migration structure tests.

Verified:

- `node --test tests/*.test.ts`: 3 passed, 0 failed.

Not verified:

- PostgreSQL execution of the migrations.
- Cross-tenant adversarial access.
- Next.js build and TypeScript build due to an incomplete package installation
  in the current environment.
