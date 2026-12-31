# Deployment

## Current status

The repository does not have GitHub Pages enabled (`GET /repos/Bekansi/Bekansi-ERP/pages`
returns `404`, and repository metadata reports `has_pages: false`). The failed
`actions/configure-pages@v5` step is therefore correctly reporting that no Pages
site exists. The workflow already had `contents: read`, `pages: write`, and
`id-token: write`; permissions were not the cause.

GitHub Pages is not an appropriate production target for this application. The
Next.js build contains dynamic `/api/v1/session` and `/api/v1/warehouses`
handlers which authenticate requests and use PostgreSQL. The database layer
requires server-only secrets, signed tenant context, and TLS. A static export
cannot run those handlers or connect securely to the database. The current
homepage happens to prerender as HTML, but that does not make the ERP static.

The old Pages workflow has been replaced with a CI workflow. CI runs the locked
test, lint, type-check, and production build commands, then verifies that the
generated output includes both the static homepage and the server-side API
handlers. It does not deploy or publish the `.next` directory as a static
artifact.

## Recommended production architecture

Use a server-capable Next.js runtime, with Cloudflare Workers and OpenNext as the
preferred target to evaluate, plus a separately managed PostgreSQL service.
Next.js 16.5.3 is in the current OpenNext Cloudflare adapter's declared
compatibility range. However, this repository uses the Node `pg` driver, and
its database connectivity, TLS, and pooling must be validated in the Cloudflare
Workers runtime before production is selected. If that integration is not
supported by the chosen database service, use a Node.js host for the Next.js
server rather than removing backend functionality or exporting a static site.

No Cloudflare deployment configuration, Cloudflare credentials, production
database, or production authentication provider was available in this session.
The repository Actions settings API was not accessible to this session, so
existing Actions secrets could not be inspected. For that reason, this change
does not add an unverified Workers deployment workflow or claim a successful
deployment.

## Required production setup

1. In a Cloudflare account, validate the OpenNext build and production preview
   against the selected PostgreSQL provider. Confirm server-side `pg` TCP/TLS
   connectivity, connection pooling, route handlers, and authentication.
2. Provision production runtime secrets in Cloudflare Workers using its secret
   store (not in the repository or client bundle): `DATABASE_URL`,
   `SUPABASE_URL`, and `TENANT_CONTEXT_SIGNING_KEY`. Configure
   `SUPABASE_JWT_SECRET` only if the deployment intentionally uses the
   supported legacy HS256 verification mode. Use production credentials and a
   signing key provisioned in the database; never reuse test fixtures.
3. Create a least-privilege Cloudflare API token for deployment and add it and
   the Cloudflare account ID as `CLOUDFLARE_API_TOKEN` and
   `CLOUDFLARE_ACCOUNT_ID` repository Actions secrets. A dedicated deployment
   workflow should install adapter versions locked in `package-lock.json`,
   build with OpenNext, validate the Worker output, deploy with Wrangler, and
   verify the resulting deployment URL and HTTP response.
4. Run the PostgreSQL integration/security tests against a fresh isolated
   verification database, then smoke-test the deployed homepage and protected
   API using non-production test identities. Do not connect the local
   integration test fixture to production.

No GitHub Pages setting change is required or recommended. Enabling Pages with
the current source would only hide the setup error; it would not deploy a
functional ERP backend.

## Verified repository facts

- Next.js 16.5.3, React 19, TypeScript, Node.js, and PostgreSQL via `pg`.
- App Router route handlers provide session and warehouse APIs.
- JWT validation supports Supabase JWKS and an optional server-only HS256
  secret. Database transactions verify signed tenant/branch context and rely
  on database RBAC.
- The repository contains no configured live provider, production database,
  background worker, file-storage integration, or implemented AI integration.
  `OPENAI_API_KEY` appears in `.env.example`, but is not evidence of a live
  integration.
- No production deployment URL exists yet.
