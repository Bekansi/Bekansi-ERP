import "server-only";

import {
  createRemoteJWKSet,
  errors,
  jwtVerify,
  type JWTPayload,
  type RemoteJWKSet,
} from "jose";

const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const jwksByUrl = new Map<string, RemoteJWKSet>();

export class AuthenticationError extends Error {}

export class AuthenticationConfigurationError extends Error {}

export function extractBearerToken(authorization: string | null): string {
  const match = authorization?.match(/^Bearer ([^\s]+)$/i);
  if (!match) {
    throw new AuthenticationError("A bearer token is required");
  }
  return match[1];
}

function getIssuerUrl(): URL {
  const configuredUrl = process.env.SUPABASE_URL;
  if (!configuredUrl) {
    throw new AuthenticationConfigurationError(
      "Authentication is not configured",
    );
  }

  let url: URL;
  try {
    url = new URL(configuredUrl);
  } catch {
    throw new AuthenticationConfigurationError(
      "Authentication configuration is invalid",
    );
  }

  const localHttpAllowed =
    process.env.NODE_ENV !== "production" &&
    (url.hostname === "localhost" ||
      url.hostname === "127.0.0.1" ||
      url.hostname === "[::1]");
  if (
    url.pathname !== "/" ||
    (url.protocol !== "https:" && !(url.protocol === "http:" && localHttpAllowed)) ||
    url.username ||
    url.password ||
    url.search ||
    url.hash
  ) {
    throw new AuthenticationConfigurationError(
      "Authentication configuration must use a secure origin",
    );
  }

  return url;
}

function getJwks(issuerUrl: URL): RemoteJWKSet {
  const jwksUrl = new URL("/auth/v1/.well-known/jwks.json", issuerUrl);
  let jwks = jwksByUrl.get(jwksUrl.href);
  if (!jwks) {
    jwks = createRemoteJWKSet(jwksUrl, { timeoutDuration: 5000 });
    jwksByUrl.set(jwksUrl.href, jwks);
  }
  return jwks;
}

export async function verifyAccessToken(token: string): Promise<{
  subjectId: string;
  claims: JWTPayload;
}> {
  const issuerUrl = getIssuerUrl();
  const issuer = new URL("/auth/v1", issuerUrl).origin + "/auth/v1";
  const secret = process.env.SUPABASE_JWT_SECRET;

  let key: Uint8Array | RemoteJWKSet;
  let algorithms: string[];
  if (secret) {
    if (Buffer.byteLength(secret, "utf8") < 32) {
      throw new AuthenticationConfigurationError(
        "Authentication signing key configuration is invalid",
      );
    }
    key = new TextEncoder().encode(secret);
    algorithms = ["HS256"];
  } else {
    key = getJwks(issuerUrl);
    algorithms = ["ES256", "RS256"];
  }

  let payload: JWTPayload;
  try {
    ({ payload } = await jwtVerify(token, key, {
      algorithms,
      audience: "authenticated",
      issuer,
      maxTokenAge: "1 hour",
      requiredClaims: ["sub", "exp", "iat", "iss", "aud"],
      clockTolerance: 5,
    }));
  } catch (error) {
    if (error instanceof errors.JOSEError) {
      throw new AuthenticationError("The bearer token is invalid");
    }
    throw new AuthenticationConfigurationError(
      "Authentication provider could not be reached",
    );
  }

  if (
    payload.role !== "authenticated" ||
    !payload.sub ||
    !uuidPattern.test(payload.sub)
  ) {
    throw new AuthenticationError("The bearer token subject is invalid");
  }

  return { subjectId: payload.sub, claims: payload };
}
