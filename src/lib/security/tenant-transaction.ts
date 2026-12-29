import "server-only";

import { createHmac, randomUUID } from "node:crypto";
import pg from "pg";
import { requireServerEnvironment } from "../environment.ts";
import { safeErrorMetadata } from "./error-metadata.ts";

const { Pool } = pg;
const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
let pool: pg.Pool | undefined;

export class TenantAccessDeniedError extends Error {}

export type TenantRequestContext = {
  subjectId: string;
  tenantId: string;
  branchId?: string;
  requestId?: string;
};

function getPool(): pg.Pool {
  if (!pool) {
    const connectionString = requireServerEnvironment("DATABASE_URL");
    if (process.env.NODE_ENV === "production") {
      const databaseUrl = new URL(connectionString);
      if (!["require", "verify-ca", "verify-full"].includes(
        databaseUrl.searchParams.get("sslmode") ?? "",
      )) {
        throw new Error("Production database connections must require TLS");
      }
    }
    pool = new Pool({ connectionString, max: 10, connectionTimeoutMillis: 5000 });
    pool.on("error", (error) => {
      console.error(
        "Unexpected idle database client error",
        safeErrorMetadata(error),
      );
    });
  }
  return pool;
}

function requireUuid(value: string, label: string): void {
  if (!uuidPattern.test(value)) {
    throw new TypeError(`${label} must be a UUID`);
  }
}

function getContextSigningKey(): Buffer {
  const configuredKey = requireServerEnvironment(
    "TENANT_CONTEXT_SIGNING_KEY",
  );
  if (!/^(?:[0-9a-fA-F]{2}){32,}$/.test(configuredKey)) {
    throw new Error(
      "TENANT_CONTEXT_SIGNING_KEY must be at least 32 bytes encoded as hex",
    );
  }
  return Buffer.from(configuredKey, "hex");
}

function buildSignedContext(context: TenantRequestContext): {
  payload: string;
  signature: string;
} {
  requireUuid(context.subjectId, "Authentication subject");
  requireUuid(context.tenantId, "Tenant selector");
  if (context.branchId) {
    requireUuid(context.branchId, "Branch selector");
  }

  const exp = Math.floor(Date.now() / 1000) + 60;
  const payload = JSON.stringify({
    sub: context.subjectId,
    tenant_id: context.tenantId,
    ...(context.branchId ? { branch_id: context.branchId } : {}),
    request_id: context.requestId ?? randomUUID(),
    exp,
  });
  const signature = createHmac("sha256", getContextSigningKey())
    .update(payload, "utf8")
    .digest("hex");
  return { payload, signature };
}

export async function withTenantTransaction<T>(
  context: TenantRequestContext,
  operation: (client: pg.PoolClient) => Promise<T>,
): Promise<T> {
  const signedContext = buildSignedContext(context);
  const client = await getPool().connect();
  let transactionOpen = false;
  try {
    await client.query("BEGIN");
    transactionOpen = true;
    await client.query(
      `SELECT
         set_config('app.tenant_context', $1, true),
         set_config('app.tenant_context_signature', $2, true)`,
      [signedContext.payload, signedContext.signature],
    );

    const identity = await client.query<{
      tenant_id: string | null;
      user_id: string | null;
      branch_id: string | null;
      branch_access: boolean | null;
    }>(
      `SELECT
         current_tenant_id() AS tenant_id,
         current_user_id() AS user_id,
         current_branch_id() AS branch_id,
         CASE
           WHEN current_branch_id() IS NULL THEN NULL
           ELSE has_current_branch_access(current_branch_id())
         END AS branch_access`,
    );
    const resolved = identity.rows[0];
    if (
      !resolved?.tenant_id ||
      !resolved.user_id ||
      (context.branchId && resolved.branch_access !== true)
    ) {
      throw new TenantAccessDeniedError(
        "The authenticated user is not authorized for this tenant or branch",
      );
    }

    const expectedBranch = context.branchId ?? null;
    if (
      resolved.tenant_id !== context.tenantId ||
      resolved.branch_id !== expectedBranch
    ) {
      throw new TenantAccessDeniedError(
        "The authenticated user is not authorized for this tenant or branch",
      );
    }

    const result = await operation(client);
    await client.query("COMMIT");
    transactionOpen = false;
    return result;
  } catch (error) {
    if (transactionOpen) {
      try {
        await client.query("ROLLBACK");
        transactionOpen = false;
      } catch (rollbackError) {
        client.release(
          rollbackError instanceof Error
            ? rollbackError
            : new Error("Database rollback failed"),
        );
        throw error;
      }
    }
    throw error;
  } finally {
    if (!transactionOpen) {
      client.release();
    }
  }
}

