import { spawnSync } from "node:child_process";

const targetDatabase = process.env.PHASE1_SECURITY_DATABASE_NAME;
if (
  !targetDatabase ||
  !/^bekansi_phase1_remediation_verify_[a-zA-Z0-9_]+$/.test(targetDatabase)
) {
  throw new Error(
    "Set PHASE1_SECURITY_DATABASE_NAME to an isolated local remediation test database",
  );
}

const configuredUrl = process.env.DATABASE_URL;
if (!configuredUrl) {
  throw new Error("DATABASE_URL must be set using the local development environment");
}
const databaseUrl = new URL(configuredUrl);
if (
  !["localhost", "127.0.0.1", "[::1]"].includes(databaseUrl.hostname) ||
  databaseUrl.username !== "bekansi_app"
) {
  throw new Error("PostgreSQL security tests require the local bekansi_app role");
}
databaseUrl.pathname = `/${targetDatabase}`;

const adminUrl = new URL(databaseUrl);
adminUrl.username = "postgres";
adminUrl.password = "";

process.env.DATABASE_URL = databaseUrl.href;
process.env.PHASE1_SECURITY_ADMIN_DATABASE_URL = adminUrl.href;
process.env.PHASE1_SECURITY_TEST_ENABLED = "1";
process.env.TENANT_CONTEXT_SIGNING_KEY =
  "7068617365312d706f7374677265732d746573742d7369676e696e672d6b65792d6f6e6c792d6e6f742d666f722d70726f64756374696f6e2d32303236";

const result = spawnSync(
  process.execPath,
  [
    "--conditions=react-server",
    "--test",
    "tests/phase1-postgres-security.test.ts",
  ],
  { env: process.env, stdio: "inherit" },
);
if (result.error) {
  throw result.error;
}
process.exitCode = result.status ?? 1;
