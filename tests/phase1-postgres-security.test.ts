import assert from "node:assert/strict";
import { createHmac, createHash, randomUUID } from "node:crypto";
import { createServer } from "node:http";
import test from "node:test";
import pg from "pg";
import { exportJWK, generateKeyPair, SignJWT } from "jose";
import { withTenantTransaction } from "../src/lib/security/tenant-transaction.ts";

const tenantA = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa";
const tenantB = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb";
const branchA1 = "aaaa2222-2222-2222-2222-aaaaaaaaaaaa";
const branchA2 = "aaaa2223-2222-2222-2222-aaaaaaaaaaaa";
const branchB1 = "bbbb2222-2222-2222-2222-bbbbbbbbbbbb";
const userAAdmin = "aaaa0000-0000-0000-0000-000000000001";
const userAOrdinary = "aaaa0000-0000-0000-0000-000000000002";
const userBAdmin = "bbbb0000-0000-0000-0000-000000000001";
const subjectAAdmin = "aaaa0000-0000-0000-0000-000000000101";
const subjectAOrdinary = "aaaa0000-0000-0000-0000-000000000102";
const subjectBAdmin = "bbbb0000-0000-0000-0000-000000000101";
const keyHex =
  "7068617365312d706f7374677265732d746573742d7369676e696e672d6b65792d6f6e6c792d6e6f742d666f722d70726f64756374696f6e2d32303236";
const enabled = process.env.PHASE1_SECURITY_TEST_ENABLED === "1";

function signingKey(): Buffer {
  return Buffer.from(process.env.TENANT_CONTEXT_SIGNING_KEY ?? keyHex, "hex");
}

function signedContext(
  subjectId: string,
  tenantId: string,
  branchId?: string,
  exp = Math.floor(Date.now() / 1000) + 60,
): { payload: string; signature: string; requestId: string } {
  const requestId = randomUUID();
  const payload = JSON.stringify({
    sub: subjectId,
    tenant_id: tenantId,
    ...(branchId ? { branch_id: branchId } : {}),
    request_id: requestId,
    exp,
  });
  return {
    payload,
    requestId,
    signature: createHmac("sha256", signingKey())
      .update(payload, "utf8")
      .digest("hex"),
  };
}

async function setContext(
  client: pg.PoolClient | pg.Client,
  subjectId: string,
  tenantId: string,
  branchId?: string,
): Promise<string> {
  const context = signedContext(subjectId, tenantId, branchId);
  await client.query(
    `SELECT set_config('app.tenant_context', $1, true),
            set_config('app.tenant_context_signature', $2, true)`,
    [context.payload, context.signature],
  );
  return context.requestId;
}

async function asDatabaseRole<T>(
  client: pg.Client,
  role: string,
  subjectId: string,
  tenantId: string,
  branchId: string | undefined,
  operation: (client: pg.Client, requestId: string) => Promise<T>,
): Promise<T> {
  await client.query("BEGIN");
  try {
    await client.query(`SET LOCAL ROLE ${role}`);
    const requestId = await setContext(client, subjectId, tenantId, branchId);
    const result = await operation(client, requestId);
    await client.query("COMMIT");
    return result;
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  }
}

async function asApp(
  subjectId: string,
  tenantId: string,
  branchId: string | undefined,
  operation: (client: pg.PoolClient) => Promise<unknown>,
): Promise<unknown> {
  return withTenantTransaction(
    { subjectId, tenantId, branchId },
    operation,
  );
}

test(
  "real PostgreSQL enforces signed identity, tenant isolation, branch access, RBAC, and audit invariants",
  { skip: !enabled },
  async () => {
    const adminUrl = process.env.PHASE1_SECURITY_ADMIN_DATABASE_URL;
    assert.ok(adminUrl, "local test administrator URL must be configured");
    const client = new pg.Client({
      connectionString: adminUrl,
      connectionTimeoutMillis: 5000,
    });
    await client.connect();
    try {
      const unsigned = await asDatabaseRole(
        client,
        "tenant_a_ordinary_app",
        subjectAOrdinary,
        tenantA,
        branchA2,
        async (roleClient) => {
          const result = await roleClient.query<{
            tenant_id: string | null;
            visible_companies: string;
            visible_branches: string;
            manipulated_branch: string;
          }>(
            `SELECT current_tenant_id() AS tenant_id,
                    (SELECT count(*) FROM companies) AS visible_companies,
                    (SELECT count(*) FROM branches) AS visible_branches,
                    (SELECT count(*) FROM branches
                      WHERE id = $1) AS manipulated_branch`,
            [branchA1],
          );
          return result.rows[0];
        },
      );
      assert.equal(unsigned.tenant_id, tenantA);
      assert.equal(unsigned.visible_companies, "1");
      assert.equal(unsigned.visible_branches, "1");
      assert.equal(unsigned.manipulated_branch, "0");

      await assert.rejects(
        asDatabaseRole(
          client,
          "tenant_a_ordinary_app",
          subjectAOrdinary,
          tenantA,
          branchA2,
          async (roleClient) => {
            await roleClient.query(
              `INSERT INTO companies(id, tenant_id, name)
               VALUES ($1, $2, 'cross-tenant insert')`,
              [randomUUID(), tenantB],
            );
          },
        ),
        (error: unknown) =>
          error instanceof Error &&
          "code" in error &&
          error.code === "42501",
      );

      const foreignMutation = await asDatabaseRole(
        client,
        "tenant_a_ordinary_app",
        subjectAOrdinary,
        tenantA,
        branchA2,
        async (roleClient) => {
          const updated = await roleClient.query(
            `UPDATE companies SET name = 'tampered'
             WHERE id = '22222222-2222-2222-2222-222222222222'`,
          );
          const deleted = await roleClient.query(
            `DELETE FROM companies
             WHERE id = '22222222-2222-2222-2222-222222222222'`,
          );
          return { updated: updated.rowCount, deleted: deleted.rowCount };
        },
      );
      assert.deepEqual(foreignMutation, { updated: 0, deleted: 0 });

      await assert.rejects(
        asDatabaseRole(
          client,
          "tenant_a_ordinary_app",
          subjectAOrdinary,
          tenantA,
          branchA2,
          async (roleClient) => {
            await roleClient.query(
              `INSERT INTO user_roles(tenant_id, user_id, role_id)
               VALUES ($1, $2, 'aaaa1111-1111-1111-1111-aaaaaaaaaaaa')`,
              [tenantA, userAOrdinary],
            );
          },
        ),
        (error: unknown) =>
          error instanceof Error &&
          "code" in error &&
          error.code === "42501",
      );

      await assert.rejects(
        asDatabaseRole(
          client,
          "tenant_a_ordinary_app",
          subjectAOrdinary,
          tenantA,
          branchA2,
          async (roleClient) => {
            await roleClient.query(
              `INSERT INTO user_branch_access(
                 tenant_id, user_id, branch_id, granted_by
               ) VALUES ($1, $2, $3, $2)`,
              [tenantA, userAOrdinary, branchA1],
            );
          },
        ),
        (error: unknown) =>
          error instanceof Error &&
          "code" in error &&
          error.code === "42501",
      );

      const ordinaryAuditVisibility = await asDatabaseRole(
        client,
        "tenant_a_ordinary_app",
        subjectAOrdinary,
        tenantA,
        branchA2,
        async (roleClient) => {
          const result = await roleClient.query(
            "SELECT count(*) FROM audit_events",
          );
          return result.rows[0].count;
        },
      );
      assert.equal(ordinaryAuditVisibility, "0");

      await assert.rejects(
        asDatabaseRole(
          client,
          "tenant_a_ordinary_app",
          subjectAOrdinary,
          tenantA,
          branchA2,
          async (roleClient) => {
            await roleClient.query(
              `INSERT INTO audit_events(
                 tenant_id, actor_id, action, entity_name, entity_id, event_hash
               ) VALUES ($1, $2, 'forged_actor', 'test', 'actor', 'placeholder')`,
              [tenantA, userAAdmin],
            );
          },
        ),
        (error: unknown) =>
          error instanceof Error &&
          "code" in error &&
          error.code === "42501",
      );

      await assert.rejects(
        asDatabaseRole(
          client,
          "tenant_a_ordinary_app",
          subjectAOrdinary,
          tenantA,
          branchA2,
          async (roleClient) => {
            await roleClient.query(
              `INSERT INTO audit_events(
                 tenant_id, actor_id, action, entity_name, entity_id, event_hash
               ) VALUES ($1, $2, 'foreign_tenant', 'test', 'tenant', 'placeholder')`,
              [tenantB, userBAdmin],
            );
          },
        ),
        (error: unknown) =>
          error instanceof Error &&
          "code" in error &&
          error.code === "42501",
      );

      const systemAdmin = await asDatabaseRole(
        client,
        "tenant_b_app",
        subjectBAdmin,
        tenantB,
        branchB1,
        async (roleClient) => {
          const result = await roleClient.query<{
            platform_admin: boolean;
            approval_authority: boolean;
          }>(
            `SELECT has_permission('platform.tenant.manage') AS platform_admin,
                    has_permission('approval.decide') AS approval_authority`,
          );
          return result.rows[0];
        },
      );
      assert.deepEqual(systemAdmin, {
        platform_admin: true,
        approval_authority: false,
      });

      const systemOperationId = randomUUID();
      const systemApprovalId = await asApp(
        subjectBAdmin,
        tenantB,
        branchB1,
        async (appClient) => {
          const result = await appClient.query(
            `SELECT submit_approval(
               $1, $2, 'test-operation', $3, 'test.execute', $4
             ) AS approval_id`,
            [
              branchB1,
              systemOperationId,
              systemOperationId,
              createHash("sha256").update(systemOperationId).digest("hex"),
            ],
          );
          return result.rows[0].approval_id as string;
        },
      );
      await assert.rejects(
        asApp(subjectBAdmin, tenantB, branchB1, async (appClient) => {
          await appClient.query(
            "SELECT decide_approval($1, true, 'platform admin attempt')",
            [systemApprovalId],
          );
        }),
      );

      const rollbackEntityId = randomUUID();
      await assert.rejects(
        asDatabaseRole(
          client,
          "tenant_a_admin_app",
          subjectAAdmin,
          tenantA,
          branchA1,
          async (roleClient) => {
            await roleClient.query(
              `INSERT INTO companies(id, tenant_id, name)
               VALUES ($1, $2, 'rolled back audited company')`,
              [rollbackEntityId, tenantA],
            );
            throw new Error("force transaction rollback");
          },
        ),
        /force transaction rollback/,
      );
      const rolledBack = await client.query(
        "SELECT count(*) FROM companies WHERE id = $1",
        [rollbackEntityId],
      );
      assert.equal(rolledBack.rows[0].count, "0");

      const committedEntityId = randomUUID();
      const auditRequestId = await asDatabaseRole(
        client,
        "tenant_a_admin_app",
        subjectAAdmin,
        tenantA,
        branchA1,
        async (roleClient, requestId) => {
          await roleClient.query(
            `INSERT INTO companies(id, tenant_id, name)
             VALUES ($1, $2, 'audited company')`,
            [committedEntityId, tenantA],
          );
          await roleClient.query(
            "UPDATE companies SET name = 'audited company update' WHERE id = $1",
            [committedEntityId],
          );
          await roleClient.query(
            "DELETE FROM companies WHERE id = $1",
            [committedEntityId],
          );
          return requestId;
        },
      );
      const auditEvidence = await asDatabaseRole(
        client,
        "tenant_a_admin_app",
        subjectAAdmin,
        tenantA,
        branchA1,
        async (roleClient) => {
          const rows = await roleClient.query<{
            action: string;
            actor_id: string;
            branch_id: string;
            request_id: string;
            database_principal: string;
          }>(
            `SELECT events.action, events.actor_id, events.branch_id,
                    events.request_id, events.database_principal
             FROM audit_events AS events
             JOIN audit_event_order AS event_order
               ON event_order.event_id = events.id
             WHERE events.entity_name = 'companies'
               AND events.entity_id = $1
             ORDER BY event_order.event_order`,
            [committedEntityId],
          );
          const chain = await roleClient.query(
            "SELECT verify_audit_hash_chain($1) AS valid",
            [tenantA],
          );
          return { events: rows.rows, chainValid: chain.rows[0].valid };
        },
      );
      assert.deepEqual(
        auditEvidence.events.map((row) => row.action),
        ["INSERT", "UPDATE", "DELETE"],
      );
      for (const event of auditEvidence.events) {
        assert.equal(event.actor_id, userAAdmin);
        assert.equal(event.branch_id, branchA1);
        assert.equal(event.request_id, auditRequestId);
        assert.equal(event.database_principal, "tenant_a_admin_app");
      }
      assert.equal(auditEvidence.chainValid, true);

      const immutableRows = await asDatabaseRole(
        client,
        "tenant_a_admin_app",
        subjectAAdmin,
        tenantA,
        branchA1,
        async (roleClient) => {
          const updated = await roleClient.query(
            `UPDATE audit_events SET action = 'tenant_tamper'
             WHERE tenant_id = $1`,
            [tenantA],
          );
          const deleted = await roleClient.query(
            "DELETE FROM audit_events WHERE tenant_id = $1",
            [tenantA],
          );
          return { updated: updated.rowCount, deleted: deleted.rowCount };
        },
      );
      assert.deepEqual(immutableRows, { updated: 0, deleted: 0 });

      await assert.rejects(
        asApp(subjectAAdmin, tenantA, branchA1, async (appClient) => {
          await appClient.query(
            `INSERT INTO companies(id, tenant_id, name)
             VALUES ($1, $2, 'runtime direct write must fail')`,
            [randomUUID(), tenantA],
          );
        }),
        (error: unknown) =>
          error instanceof Error &&
          "code" in error &&
          error.code === "42501",
      );

      const runtimePrivileges = await asApp(
        subjectAAdmin,
        tenantA,
        branchA1,
        async (appClient) => {
          const result = await appClient.query<{
            can_select_company: boolean;
            can_insert_company: boolean;
            can_update_role: boolean;
          }>(
            `SELECT has_table_privilege(current_user, 'companies', 'SELECT')
                      AS can_select_company,
                    has_table_privilege(current_user, 'companies', 'INSERT')
                      AS can_insert_company,
                    has_table_privilege(current_user, 'user_roles', 'UPDATE')
                      AS can_update_role`,
          );
          return result.rows[0];
        },
      );
      assert.deepEqual(runtimePrivileges, {
        can_select_company: false,
        can_insert_company: false,
        can_update_role: false,
      });

      const disposableRoleId = randomUUID();
      const roleCascadeEvidence = await asDatabaseRole(
        client,
        "tenant_a_admin_app",
        subjectAAdmin,
        tenantA,
        branchA1,
        async (roleClient) => {
          await roleClient.query(
            "INSERT INTO roles(id, tenant_id, name) VALUES ($1, $2, $3)",
            [disposableRoleId, tenantA, `security-test-${disposableRoleId}`],
          );
          await roleClient.query(
            `INSERT INTO role_permissions(tenant_id, role_id, permission_id)
             SELECT $1, $2, id
             FROM permissions WHERE code = 'company.manage'`,
            [tenantA, disposableRoleId],
          );
          const result = await roleClient.query(
            "DELETE FROM roles WHERE id = $1 AND tenant_id = $2",
            [disposableRoleId, tenantA],
          );
          const events = await roleClient.query<{ action: string }>(
            `SELECT events.action
             FROM audit_events AS events
             JOIN audit_event_order AS event_order
               ON event_order.event_id = events.id
             WHERE events.tenant_id = $1
               AND events.entity_name = 'role_permissions'
               AND COALESCE(events.old_value ->> 'role_id',
                            events.new_value ->> 'role_id') = $2
             ORDER BY event_order.event_order`,
            [tenantA, disposableRoleId],
          );
          const chain = await roleClient.query(
            "SELECT verify_audit_hash_chain($1) AS valid",
            [tenantA],
          );
          return {
            deletedRoleCount: result.rowCount,
            permissionEvents: events.rows.map((row) => row.action),
            chainValid: chain.rows[0].valid,
          };
        },
      );
      assert.deepEqual(roleCascadeEvidence, {
        deletedRoleCount: 1,
        permissionEvents: ["INSERT", "DELETE"],
        chainValid: true,
      });
    } finally {
      await client.end();
    }
  },
);

test(
  "protected session and warehouse APIs enforce tenant, branch, RBAC, and audit controls in PostgreSQL",
  { skip: !enabled },
  async () => {
    const { privateKey, publicKey } = await generateKeyPair("ES256");
    const publicJwk = await exportJWK(publicKey);
    const server = createServer((request, response) => {
      if (request.url !== "/auth/v1/.well-known/jwks.json") {
        response.writeHead(404).end();
        return;
      }
      response.writeHead(200, { "content-type": "application/json" });
      response.end(
        JSON.stringify({
          keys: [
            {
              ...publicJwk,
              kid: "local-api-key",
              use: "sig",
              alg: "ES256",
            },
          ],
        }),
      );
    });
    await new Promise<void>((resolve) =>
      server.listen(0, "127.0.0.1", resolve),
    );
    const address = server.address();
    assert.ok(address && typeof address !== "string");
    const issuer = `http://127.0.0.1:${address.port}/auth/v1`;
    process.env.SUPABASE_URL = `http://127.0.0.1:${address.port}`;
    process.env.NODE_ENV = "test";

    try {
      const { GET: getSession } = await import(
        "../src/app/api/v1/session/route.ts"
      );
      const {
        GET: listWarehouses,
        POST: createWarehouse,
      } = await import("../src/app/api/v1/warehouses/route.ts");
      async function token(subjectId: string): Promise<string> {
        return new SignJWT({ role: "authenticated" })
          .setProtectedHeader({ alg: "ES256", kid: "local-api-key" })
          .setSubject(subjectId)
          .setIssuer(issuer)
          .setAudience("authenticated")
          .setIssuedAt()
          .setExpirationTime("5m")
          .sign(privateKey);
      }
      async function requestWithScope(
        route: "/api/v1/session" | "/api/v1/warehouses",
        jwt: string | undefined,
        tenantId = tenantA,
        branchId?: string,
        init: RequestInit = {},
      ): Promise<Response> {
        const headers = new Headers();
        if (jwt) {
          headers.set("authorization", `Bearer ${jwt}`);
        }
        headers.set("x-tenant-id", tenantId);
        if (branchId !== undefined) {
          headers.set("x-branch-id", branchId);
        }
        new Headers(init.headers).forEach((value, key) => {
          headers.set(key, value);
        });
        const request = new Request(`http://local.test${route}`, {
          ...init,
          headers,
        });
        if (route === "/api/v1/session") {
          return getSession(request);
        }
        return init.method === "POST"
          ? createWarehouse(request)
          : listWarehouses(request);
      }

      async function getSessionResponse(
        jwt: string | undefined,
        tenantId = tenantA,
        branchId?: string,
      ): Promise<Response> {
        return requestWithScope(
          "/api/v1/session",
          jwt,
          tenantId,
          branchId,
        );
      }

      async function warehouseRequest(
        method: "GET" | "POST",
        jwt: string | undefined,
        tenantId = tenantA,
        branchId?: string,
        body?: unknown,
      ): Promise<Response> {
        return requestWithScope(
          "/api/v1/warehouses",
          jwt,
          tenantId,
          branchId,
          {
            method,
            ...(method === "POST"
              ? {
                  headers: { "content-type": "application/json" },
                  body: JSON.stringify(body),
                }
              : {}),
          },
        );
      }

      assert.equal((await getSessionResponse(undefined)).status, 401);
      const adminToken = await token(subjectAAdmin);
      const adminSession = await getSessionResponse(
        adminToken,
        tenantA,
        branchA1,
      );
      assert.equal(adminSession.status, 200);
      assert.equal(adminSession.headers.get("cache-control"), "no-store");
      assert.deepEqual(await adminSession.json(), {
        session: {
          user_id: userAAdmin,
          tenant_id: tenantA,
          branch_id: branchA1,
        },
      });

      const ordinaryToken = await token(subjectAOrdinary);
      assert.equal(
        (await getSessionResponse(ordinaryToken, tenantA, branchA1)).status,
        403,
      );
      assert.equal(
        (await getSessionResponse(ordinaryToken, tenantA, branchA2)).status,
        200,
      );
      assert.equal(
        (await getSessionResponse(adminToken, tenantB, branchB1)).status,
        403,
      );
      assert.equal(
        (await getSessionResponse(adminToken, "not-a-tenant")).status,
        400,
      );
      assert.equal(
        (await getSessionResponse(adminToken, tenantA, "")).status,
        400,
      );
      assert.equal(
        (
          await getSessionResponse(
            `${adminToken.slice(0, -4)}xxxx`,
            tenantA,
            branchA1,
          )
        ).status,
        401,
      );

      assert.equal(
        (await warehouseRequest("GET", undefined, tenantA, branchA1)).status,
        401,
      );
      assert.equal((await warehouseRequest("GET", adminToken)).status, 400);

      const warehouseCode = `T-${randomUUID()
        .replace(/-/g, "")
        .slice(0, 10)
        .toUpperCase()}`;
      const createdWarehouseResponse = await warehouseRequest(
        "POST",
        adminToken,
        tenantA,
        branchA1,
        { code: warehouseCode, name: "Dukem Main Warehouse" },
      );
      assert.equal(createdWarehouseResponse.status, 201);
      const createdWarehouseBody = (await createdWarehouseResponse.json()) as {
        warehouse: {
          id: string;
          branch_id: string;
          code: string;
          name: string;
        };
      };
      const createdWarehouse = createdWarehouseBody.warehouse;
      assert.equal(createdWarehouse.branch_id, branchA1);
      assert.equal(createdWarehouse.code, warehouseCode);
      assert.equal(createdWarehouse.name, "Dukem Main Warehouse");

      const branchWarehouseResponse = await warehouseRequest(
        "GET",
        adminToken,
        tenantA,
        branchA1,
      );
      assert.equal(branchWarehouseResponse.status, 200);
      const branchWarehouseBody = (await branchWarehouseResponse.json()) as {
        warehouses: Array<{ id: string }>;
      };
      assert.ok(
        branchWarehouseBody.warehouses.some(
          (warehouse) => warehouse.id === createdWarehouse.id,
        ),
      );

      const otherBranchResponse = await warehouseRequest(
        "GET",
        adminToken,
        tenantA,
        branchA2,
      );
      assert.equal(otherBranchResponse.status, 200);
      assert.deepEqual(await otherBranchResponse.json(), { warehouses: [] });

      assert.equal(
        (
          await warehouseRequest(
            "POST",
            ordinaryToken,
            tenantA,
            branchA2,
            { code: "ORDINARY", name: "Unauthorized Warehouse" },
          )
        ).status,
        403,
      );
      assert.equal(
        (
          await warehouseRequest("GET", adminToken, tenantA, branchB1)
        ).status,
        403,
      );
      assert.equal(
        (
          await warehouseRequest("POST", adminToken, tenantA, branchA1, {
            code: warehouseCode,
            name: "Duplicate Warehouse",
          })
        ).status,
        409,
      );
      assert.equal(
        (
          await warehouseRequest("POST", adminToken, tenantA, branchA1, {
            code: "INVALID",
            name: "Bad Warehouse",
            active: false,
          })
        ).status,
        400,
      );

      const warehouseAudit = await asApp(
        subjectAAdmin,
        tenantA,
        branchA1,
        async (client) => {
          const events = await client.query<{
            action: string;
            actor_id: string;
            tenant_id: string;
            branch_id: string;
          }>(
            `SELECT action, actor_id, tenant_id, branch_id
             FROM audit_events
             WHERE entity_name = 'warehouses' AND entity_id = $1`,
            [createdWarehouse.id],
          );
          const chain = await client.query(
            "SELECT verify_audit_hash_chain($1) AS valid",
            [tenantA],
          );
          return { events: events.rows, chainValid: chain.rows[0].valid };
        },
      );
      assert.deepEqual(warehouseAudit, {
        events: [
          {
            action: "INSERT",
            actor_id: userAAdmin,
            tenant_id: tenantA,
            branch_id: branchA1,
          },
        ],
        chainValid: true,
      });

      await assert.rejects(
        asApp(subjectAAdmin, tenantA, branchA1, async (client) => {
          await client.query("SELECT id FROM warehouses");
        }),
        (error: unknown) =>
          error instanceof Error &&
          "code" in error &&
          error.code === "42501",
      );
    } finally {
      delete process.env.SUPABASE_URL;
      await new Promise<void>((resolve, reject) =>
        server.close((error) => (error ? reject(error) : resolve())),
      );
    }
  },
);

test(
  "maker-checker approvals and idempotency are transaction-safe and replay-protected",
  { skip: !enabled },
  async () => {
    const sameMakerOperationId = randomUUID();
    const sameMakerHash = createHash("sha256")
      .update(`same-maker:${sameMakerOperationId}`)
      .digest("hex");
    const sameMakerApprovalId = await asApp(
      subjectAAdmin,
      tenantA,
      branchA1,
      async (client) => {
        const result = await client.query(
          `SELECT submit_approval(
             $1, $2, 'test-operation', $3, 'test.execute', $4
           ) AS approval_id`,
          [
            branchA1,
            sameMakerOperationId,
            sameMakerOperationId,
            sameMakerHash,
          ],
        );
        return result.rows[0].approval_id as string;
      },
    );
    await assert.rejects(
      asApp(subjectAAdmin, tenantA, branchA1, async (client) => {
        await client.query(
          "SELECT decide_approval($1, true, 'same-user decision')",
          [sameMakerApprovalId],
        );
      }),
    );

    const operationId = randomUUID();
    const requestHash = createHash("sha256")
      .update(`approval:${operationId}`)
      .digest("hex");
    const approvalId = await asApp(
      subjectAOrdinary,
      tenantA,
      branchA2,
      async (client) => {
        const result = await client.query(
          `SELECT submit_approval(
             $1, $2, 'test-operation', $3, 'test.execute', $4
           ) AS approval_id`,
          [branchA2, operationId, operationId, requestHash],
        );
        return result.rows[0].approval_id as string;
      },
    );
    assert.ok(approvalId);

    await assert.rejects(
      asApp(subjectAOrdinary, tenantA, branchA2, async (client) => {
        await client.query(
          "SELECT decide_approval($1, true, 'self approval')",
          [approvalId],
        );
      }),
    );
    await assert.rejects(
      asApp(subjectAAdmin, tenantA, branchA1, async (client) => {
        await client.query(
          "SELECT decide_approval($1, true, 'wrong branch')",
          [approvalId],
        );
      }),
    );
    const approvalStatus = await asApp(
      subjectAAdmin,
      tenantA,
      branchA2,
      async (client) => {
        const result = await client.query(
          "SELECT decide_approval($1, true, 'approved by a different user') AS status",
          [approvalId],
        );
        return result.rows[0].status;
      },
    );
    assert.equal(approvalStatus, "approved");

    const rollbackKey = `rollback-${randomUUID()}`;
    const rollbackHash = createHash("sha256").update(rollbackKey).digest("hex");
    await assert.rejects(
      asApp(subjectAOrdinary, tenantA, branchA2, async (client) => {
        await client.query("SELECT claim_idempotency_operation($1, $2)", [
          rollbackKey,
          rollbackHash,
        ]);
        throw new Error("rollback idempotency claim");
      }),
      /rollback idempotency claim/,
    );
    const reclaimed = await asApp(
      subjectAOrdinary,
      tenantA,
      branchA2,
      async (client) => {
        const result = await client.query(
          "SELECT claim_idempotency_operation($1, $2) AS claim",
          [rollbackKey, rollbackHash],
        );
        return result.rows[0].claim.status;
      },
    );
    assert.equal(reclaimed, "claimed");

    const concurrentKey = `concurrent-${randomUUID()}`;
    const concurrentHash = createHash("sha256")
      .update(concurrentKey)
      .digest("hex");
    const claimAndComplete = async () =>
      asApp(subjectAOrdinary, tenantA, branchA2, async (client) => {
        const claim = await client.query(
          "SELECT claim_idempotency_operation($1, $2) AS claim",
          [concurrentKey, concurrentHash],
        );
        const status = claim.rows[0].claim.status as string;
        if (status === "claimed") {
          await new Promise((resolve) => setTimeout(resolve, 50));
          await client.query(
            "SELECT complete_idempotency_operation($1, $2, $3::jsonb)",
            [concurrentKey, concurrentHash, JSON.stringify({ accepted: true })],
          );
        }
        return status;
      });
    const concurrentResults = await Promise.all([
      claimAndComplete(),
      claimAndComplete(),
    ]);
    assert.deepEqual([...concurrentResults].sort(), ["claimed", "replay"]);

    const replay = await asApp(
      subjectAOrdinary,
      tenantA,
      branchA2,
      async (client) => {
        const result = await client.query(
          "SELECT claim_idempotency_operation($1, $2) AS claim",
          [concurrentKey, concurrentHash],
        );
        return result.rows[0].claim;
      },
    );
    assert.deepEqual(replay, {
      status: "replay",
      result: { accepted: true },
    });
    await assert.rejects(
      asApp(subjectAOrdinary, tenantA, branchA2, async (client) => {
        await client.query(
          "SELECT claim_idempotency_operation($1, $2)",
          [concurrentKey, "f".repeat(64)],
        );
      }),
    );

    await assert.rejects(
      asApp(subjectAOrdinary, tenantA, branchA2, async (client) => {
        await client.query(
          `SELECT consume_approval(
             $1, $2, 'test-operation', $3, 'test.execute', $4
           )`,
          [approvalId, operationId, operationId, requestHash],
        );
        throw new Error("rollback approval consumption");
      }),
      /rollback approval consumption/,
    );
    const consumed = await asApp(
      subjectAOrdinary,
      tenantA,
      branchA2,
      async (client) => {
        const result = await client.query(
          `SELECT consume_approval(
             $1, $2, 'test-operation', $3, 'test.execute', $4
           ) AS consumed`,
          [approvalId, operationId, operationId, requestHash],
        );
        return result.rows[0].consumed;
      },
    );
    assert.equal(consumed, true);
    await assert.rejects(
      asApp(subjectAOrdinary, tenantA, branchA2, async (client) => {
        await client.query(
          `SELECT consume_approval(
             $1, $2, 'test-operation', $3, 'test.execute', $4
           )`,
          [approvalId, operationId, operationId, requestHash],
        );
      }),
    );
  },
);

test(
  "unsigned, invalid-signature, expired, and cross-tenant database contexts fail closed",
  { skip: !enabled },
  async () => {
    const adminUrl = process.env.PHASE1_SECURITY_ADMIN_DATABASE_URL;
    assert.ok(adminUrl);
    const client = new pg.Client({ connectionString: adminUrl });
    await client.connect();
    try {
      await client.query("BEGIN");
      await client.query("SET LOCAL ROLE tenant_a_ordinary_app");
      await client.query(
        `SELECT set_config(
           'request.jwt.claims',
           '{"tenant_id":"${tenantA}","user_id":"${userAOrdinary}"}',
           true
         )`,
      );
      let result = await client.query(
        "SELECT current_tenant_id() AS tenant_id",
      );
      assert.equal(result.rows[0].tenant_id, null);
      await client.query("ROLLBACK");

      const expired = signedContext(
        subjectAOrdinary,
        tenantA,
        branchA2,
        Math.floor(Date.now() / 1000) - 10,
      );
      await client.query("BEGIN");
      await client.query("SET LOCAL ROLE tenant_a_ordinary_app");
      await client.query(
        `SELECT set_config('app.tenant_context', $1, true),
                set_config('app.tenant_context_signature', $2, true)`,
        [expired.payload, expired.signature],
      );
      result = await client.query(
        "SELECT current_tenant_id() AS tenant_id",
      );
      assert.equal(result.rows[0].tenant_id, null);
      await client.query("ROLLBACK");

      const tampered = signedContext(
        subjectAOrdinary,
        tenantA,
        branchA2,
      );
      await client.query("BEGIN");
      await client.query("SET LOCAL ROLE tenant_a_ordinary_app");
      await client.query(
        `SELECT set_config('app.tenant_context', $1, true),
                set_config('app.tenant_context_signature', $2, true)`,
        [tampered.payload, "0".repeat(64)],
      );
      result = await client.query(
        "SELECT current_tenant_id() AS tenant_id",
      );
      assert.equal(result.rows[0].tenant_id, null);
      await client.query("ROLLBACK");

      const forgedTenant = signedContext(
        subjectAOrdinary,
        tenantB,
        branchB1,
      );
      await client.query("BEGIN");
      await client.query("SET LOCAL ROLE tenant_a_ordinary_app");
      await client.query(
        `SELECT set_config('app.tenant_context', $1, true),
                set_config('app.tenant_context_signature', $2, true)`,
        [forgedTenant.payload, forgedTenant.signature],
      );
      result = await client.query(
        "SELECT current_tenant_id() AS tenant_id",
      );
      assert.equal(result.rows[0].tenant_id, null);
      await client.query("ROLLBACK");
    } finally {
      await client.end();
    }
  },
);
