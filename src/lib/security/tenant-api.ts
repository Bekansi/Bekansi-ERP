import "server-only";

import {
  AuthenticationConfigurationError,
  AuthenticationError,
  extractBearerToken,
  verifyAccessToken,
} from "./auth.ts";

const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export class InvalidTenantScopeError extends Error {}

export type TenantApiScope = {
  subjectId: string;
  tenantId: string;
  branchId?: string;
};

export async function resolveTenantApiScope(
  request: Request,
): Promise<TenantApiScope> {
  const token = extractBearerToken(request.headers.get("authorization"));
  const { subjectId } = await verifyAccessToken(token);
  const tenantId = request.headers.get("x-tenant-id");
  const branchId = request.headers.get("x-branch-id");

  if (
    !tenantId ||
    !uuidPattern.test(tenantId) ||
    (branchId !== null && !uuidPattern.test(branchId))
  ) {
    throw new InvalidTenantScopeError("Tenant or branch selector is invalid");
  }

  return {
    subjectId,
    tenantId,
    ...(branchId ? { branchId } : {}),
  };
}

export function getTenantApiErrorStatus(error: unknown): number | undefined {
  if (error instanceof AuthenticationError) {
    return 401;
  }
  if (error instanceof AuthenticationConfigurationError) {
    return 503;
  }
  if (error instanceof InvalidTenantScopeError) {
    return 400;
  }
  return undefined;
}
