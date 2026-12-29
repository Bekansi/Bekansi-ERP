import { NextResponse, type NextRequest } from "next/server.js";
import {
  getTenantApiErrorStatus,
  resolveTenantApiScope,
} from "../../../../lib/security/tenant-api.ts";
import { requireServerEnvironment } from "../../../../lib/environment.ts";
import { safeErrorMetadata } from "../../../../lib/security/error-metadata.ts";
import {
  TenantAccessDeniedError,
  withTenantTransaction,
} from "../../../../lib/security/tenant-transaction.ts";

export const runtime = "nodejs";

export async function GET(request: NextRequest): Promise<NextResponse> {
  let scope: Awaited<ReturnType<typeof resolveTenantApiScope>>;
  try {
    scope = await resolveTenantApiScope(request);
  } catch (error) {
    const status = getTenantApiErrorStatus(error);
    if (status !== undefined) {
      return NextResponse.json(
        {
          error:
            status === 401
              ? "unauthorized"
              : status === 400
                ? "invalid_scope"
                : "authentication_unavailable",
        },
        { status },
      );
    }
    console.error("Authentication request failed", safeErrorMetadata(error));
    return NextResponse.json(
      { error: "authentication_unavailable" },
      { status: 503 },
    );
  }

  try {
    requireServerEnvironment("TENANT_CONTEXT_SIGNING_KEY");
    const session = await withTenantTransaction(scope, async (client) => {
      const result = await client.query<{
        user_id: string;
        tenant_id: string;
        branch_id: string | null;
      }>(
        `SELECT current_user_id() AS user_id,
                current_tenant_id() AS tenant_id,
                current_branch_id() AS branch_id`,
      );
      return result.rows[0];
    });
    if (!session) {
      throw new TenantAccessDeniedError("Authenticated user was not resolved");
    }
    return NextResponse.json(
      { session },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (error) {
    if (error instanceof TenantAccessDeniedError) {
      return NextResponse.json({ error: "forbidden" }, { status: 403 });
    }
    console.error(
      "Tenant-scoped session request failed",
      safeErrorMetadata(error),
    );
    return NextResponse.json(
      { error: "service_unavailable" },
      { status: 503 },
    );
  }
}
