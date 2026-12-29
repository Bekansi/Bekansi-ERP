import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

test("branch rows enforce a tenant/company consistency foreign key", async () => {
  const sql = await readFile("migrations/001_core_tenancy.sql", "utf8");
  assert.match(sql, /FOREIGN KEY \(company_id, tenant_id\)/);
  assert.match(sql, /REFERENCES companies\(id, tenant_id\)/);
  assert.match(sql, /tenant_isolation_branches/);
});

test("RBAC assignments enforce tenant consistency", async () => {
  const sql = await readFile("migrations/002_identity_and_rbac.sql", "utf8");
  assert.match(sql, /FOREIGN KEY \(user_id, tenant_id\)/);
  assert.match(sql, /FOREIGN KEY \(role_id, tenant_id\)/);
  assert.match(sql, /tenant_isolation_user_roles/);
  assert.match(sql, /role_permissions_isolation/);
});

test("audit events require tenant RLS and append-only triggers", async () => {
  const sql = await readFile("migrations/003_governance_and_audit.sql", "utf8");
  assert.match(sql, /FOR INSERT[\s\S]*WITH CHECK \(tenant_id = current_tenant_id\(\)\)/);
  assert.match(sql, /audit_events_append_only_update/);
  assert.match(sql, /audit_events_append_only_delete/);
  assert.match(sql, /DROP TRIGGER IF EXISTS audit_events_hash_chain/);
  assert.match(sql, /verify_audit_hash_chain/);
});

test("audit hash-chain trigger serializes tenant inserts", async () => {
  const sql = await readFile("migrations/003_governance_and_audit.sql", "utf8");
  assert.match(sql, /pg_advisory_xact_lock\(hashtext\(NEW\.tenant_id::text\)\)/);
});

test("audit hash-chain verification recomputes stored event hashes", async () => {
  const sql = await readFile("migrations/003_governance_and_audit.sql", "utf8");
  assert.match(sql, /expected_hash := encode[\s\S]*row_record\.tenant_id::text[\s\S]*row_record\.event_hash IS DISTINCT FROM expected_hash/);
});

test("audit actor identity is constrained to the same tenant", async () => {
  const sql = await readFile("migrations/003_governance_and_audit.sql", "utf8");
  assert.match(sql, /audit_events_actor_tenant_fk/);
  assert.match(sql, /REFERENCES users\(id, tenant_id\)/);
});

test("RBAC hardening defines permission-aware database policies", async () => {
  const sql = await readFile("migrations/004_rbac_hardening.sql", "utf8");
  assert.match(sql, /CREATE OR REPLACE FUNCTION has_permission/);
  assert.match(sql, /rbac\.role\.manage/);
  assert.match(sql, /rbac\.user\.manage/);
  assert.match(sql, /tenant_isolation_tenants_modify/);
  assert.match(sql, /tenant_isolation_tenants_update/);
  assert.match(sql, /tenant_isolation_tenants_delete/);
});

test("RBAC self-grant protection blocks direct self-assignment", async () => {
  const sql = await readFile("migrations/005_rbac_self_grant_protection.sql", "utf8");
  assert.match(sql, /user_id <> current_user_id\(\)/);
  assert.match(sql, /role_permissions_modify/);
  assert.match(sql, /user_roles\.user_id = current_user_id\(\)/);
  assert.match(sql, /ALTER TABLE permissions ENABLE ROW LEVEL SECURITY/);
});

test("audit insert policy binds event actor to authenticated user claim", async () => {
  const sql = await readFile("migrations/006_audit_actor_binding.sql", "utf8");
  assert.match(sql, /actor_id = current_user_id\(\)/);
  assert.match(sql, /actor_id IS NOT NULL/);
});

test("audit hash chain uses serialized monotonic event ordering", async () => {
  const sql = await readFile("migrations/007_audit_chain_ordering.sql", "utf8");
  assert.match(sql, /next_event_order := nextval/);
  assert.match(sql, /audit_event_order/);
  assert.match(sql, /ORDER BY event_order\.event_order DESC/);
  assert.match(sql, /ORDER BY event_order\.event_order ASC/);
  assert.match(sql, /Existing audit chain is invalid/);
  assert.match(sql, /prevent_audit_event_mutation/);
});

test("audit order metadata is tenant-filtered for verification", async () => {
  const migration = await readFile("migrations/008_audit_order_visibility.sql", "utf8");
  const sqlTest = await readFile("database/tests/phase1-audit-order.sql", "utf8");
  assert.match(migration, /USING \(tenant_id = current_tenant_id\(\)\)/);
  assert.match(migration, /SECURITY INVOKER/);
  assert.match(sqlTest, /generate_series\(1, 30\)/);
  assert.match(sqlTest, /ROLLBACK/);
});

test("audit verifier fails closed outside the claimed tenant", async () => {
  const sql = await readFile("migrations/009_audit_verifier_tenant_scope.sql", "utf8");
  assert.match(sql, /current_tenant_id\(\) IS DISTINCT FROM target_tenant_id/);
  assert.match(sql, /rolsuper OR rolbypassrls/);
  assert.match(sql, /RETURN false/);
});
