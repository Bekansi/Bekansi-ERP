import { NextResponse, type NextRequest } from "next/server.js";
import { requireServerEnvironment } from "../../../../lib/environment.ts";
import {
  getTenantApiErrorStatus,
  resolveTenantApiScope,
  type TenantApiScope,
} from "../../../../lib/security/tenant-api.ts";
import { safeErrorMetadata } from "../../../../lib/security/error-metadata.ts";
import {
  TenantAccessDeniedError,
  withTenantTransaction,
} from "../../../../lib/security/tenant-transaction.ts";

export const runtime = "nodejs";

type ScopeResolution =
  | { scope: TenantApiScope; response?: never }
  | { response: NextResponse; scope?: never };

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function databaseErrorCode(error: unknown): string | undefined {
  if (
    typeof error === "object" &&
    error !== null &&
    "code" in error &&
    typeof error.code === "string"
  ) {
    return error.code;
  }
  return undefined;
}

async function resolveScope(
  request: NextRequest,
): Promise<ScopeResolution> {
  try {
    return { scope: await resolveTenantApiScope(request) };
  } catch (error) {
    const status = getTenantApiErrorStatus(error);
    if (status !== undefined) {
      return {
        response: NextResponse.json(
          {
            error:
              status === 401
                ? "unauthorized"
                : status === 400
                  ? "invalid_scope"
                  : "authentication_unavailable",
          },
          { status },
        ),
      };
    }

    console.error(
      "Warehouse authentication failed",
      safeErrorMetadata(error),
    );
    return {
      response: NextResponse.json(
        { error: "authentication_unavailable" },
        { status: 503 },
      ),
    };
  }
}

function requireBranch(scope: TenantApiScope): NextResponse | undefined {
  if (!scope.branchId) {
    return NextResponse.json({ error: "branch_required" }, { status: 400 });
  }
  return undefined;
}

function handleDatabaseError(error: unknown): NextResponse {
  if (
    error instanceof TenantAccessDeniedError ||
    databaseErrorCode(error) === "42501"
  ) {
    return NextResponse.json({ error: "forbidden" }, { status: 403 });
  }

  const code = databaseErrorCode(error);
  if (code === "23505") {
    return NextResponse.json(
      { error: "warehouse_code_conflict" },
      { status: 409 },
    );
  }
  if (code === "22023") {
    return NextResponse.json({ error: "invalid_warehouse" }, { status: 400 });
  }

  console.error("Warehouse database request failed", safeErrorMetadata(error));
  return NextResponse.json(
    { error: "service_unavailable" },
    { status: 503 },
  );
}

export async function GET(request: NextRequest): Promise<NextResponse> {
  const scopeResolution = await resolveScope(request);
  if (scopeResolution.response) {
    return scopeResolution.response;
  }

  const { scope } = scopeResolution;
  const branchResponse = requireBranch(scope);
  if (branchResponse) {
    return branchResponse;
  }

  try {
    requireServerEnvironment("TENANT_CONTEXT_SIGNING_KEY");
    const warehouses = await withTenantTransaction(scope, async (client) => {
      const result = await client.query(
        `SELECT id, branch_id, code, name, active, created_at
         FROM public.list_branch_warehouses()`,
      );
      return result.rows;
    });
    return NextResponse.json(
      { warehouses },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (error) {
    return handleDatabaseError(error);
  }
}

export async function POST(request: NextRequest): Promise<NextResponse> {
  const scopeResolution = await resolveScope(request);
  if (scopeResolution.response) {
    return scopeResolution.response;
  }

  const { scope } = scopeResolution;
  const branchResponse = requireBranch(scope);
  if (branchResponse) {
    return branchResponse;
  }

  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return NextResponse.json({ error: "invalid_request_body" }, { status: 400 });
  }

  if (
    !isRecord(body) ||
    Object.keys(body).some((key) => key !== "code" && key !== "name") ||
    typeof body.code !== "string" ||
    !/^[A-Za-z0-9][A-Za-z0-9_-]{0,31}$/.test(body.code.trim()) ||
    typeof body.name !== "string" ||
    body.name.trim().length < 1 ||
    body.name.trim().length > 120
  ) {
    return NextResponse.json({ error: "invalid_warehouse" }, { status: 400 });
  }

  try {
    requireServerEnvironment("TENANT_CONTEXT_SIGNING_KEY");
    const warehouse = await withTenantTransaction(scope, async (client) => {
      const result = await client.query(
        `SELECT id, branch_id, code, name, active, created_at
         FROM public.create_warehouse($1, $2)`,
        [body.code, body.name],
      );
      const created = result.rows[0];
      if (!created) {
        throw new Error("Warehouse creation returned no row");
      }
      return created;
    });
    return NextResponse.json(
      { warehouse },
      { status: 201, headers: { "Cache-Control": "no-store" } },
    );
  } catch (error) {
    return handleDatabaseError(error);
  }
}
