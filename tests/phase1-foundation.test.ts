import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

test("core tenancy migration defines tenant isolation entities", async () => {
  const sql = await readFile("migrations/001_core_tenancy.sql", "utf8");
  assert.match(sql, /CREATE TABLE IF NOT EXISTS tenants/);
  assert.match(sql, /CREATE TABLE IF NOT EXISTS companies/);
  assert.match(sql, /CREATE TABLE IF NOT EXISTS branches/);
  assert.match(sql, /ALTER TABLE companies ENABLE ROW LEVEL SECURITY/);
});

test("RBAC migration defines role and permission entities", async () => {
  const sql = await readFile("migrations/002_identity_and_rbac.sql", "utf8");
  assert.match(sql, /CREATE TABLE IF NOT EXISTS roles/);
  assert.match(sql, /CREATE TABLE IF NOT EXISTS permissions/);
  assert.match(sql, /CREATE TABLE IF NOT EXISTS role_permissions/);
  assert.match(sql, /CREATE TABLE IF NOT EXISTS users/);
  assert.match(sql, /CREATE TABLE IF NOT EXISTS user_roles/);
});

test("audit migration is append-only", async () => {
  const sql = await readFile("migrations/003_governance_and_audit.sql", "utf8");
  assert.match(sql, /CREATE TABLE IF NOT EXISTS audit_events/);
  assert.match(sql, /audit_events_append_only_update/);
  assert.match(sql, /audit_events_append_only_delete/);
  assert.match(sql, /ALTER TABLE audit_events ENABLE ROW LEVEL SECURITY/);
  assert.match(sql, /audit_events_hash_chain/);
  assert.match(sql, /verify_audit_hash_chain/);
});
