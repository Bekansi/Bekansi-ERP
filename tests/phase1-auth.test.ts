import assert from "node:assert/strict";
import { createServer } from "node:http";
import test from "node:test";
import { exportJWK, generateKeyPair, SignJWT } from "jose";

const subjectId = "aaaa0000-0000-0000-0000-000000000001";

test("bearer token parsing rejects missing and malformed authorization headers", async () => {
  const { extractBearerToken } = await import("../src/lib/security/auth.ts");
  assert.throws(() => extractBearerToken(null));
  assert.throws(() => extractBearerToken("Basic abc"));
  assert.throws(() => extractBearerToken("Bearer two words"));
  assert.equal(extractBearerToken("Bearer token-value"), "token-value");
});

test("JWT verification validates signature, issuer, audience, expiry, and subject", async () => {
  const { privateKey, publicKey } = await generateKeyPair("ES256");
  const jwk = await exportJWK(publicKey);
  const jwks = { keys: [{ ...jwk, kid: "local-test-key", use: "sig", alg: "ES256" }] };
  const server = createServer((request, response) => {
    if (request.url !== "/auth/v1/.well-known/jwks.json") {
      response.writeHead(404).end();
      return;
    }
    response.writeHead(200, { "content-type": "application/json" });
    response.end(JSON.stringify(jwks));
  });
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  const address = server.address();
  assert.ok(address && typeof address !== "string");
  const issuer = `http://127.0.0.1:${address.port}/auth/v1`;
  const oldUrl = process.env.SUPABASE_URL;
  const oldSecret = process.env.SUPABASE_JWT_SECRET;
  const oldNodeEnv = process.env.NODE_ENV;
  process.env.SUPABASE_URL = `http://127.0.0.1:${address.port}`;
  process.env.NODE_ENV = "test";
  delete process.env.SUPABASE_JWT_SECRET;

  try {
    const { verifyAccessToken, AuthenticationError } = await import(
      "../src/lib/security/auth.ts"
    );
    const validToken = await new SignJWT({ role: "authenticated" })
      .setProtectedHeader({ alg: "ES256", kid: "local-test-key" })
      .setSubject(subjectId)
      .setIssuer(issuer)
      .setAudience("authenticated")
      .setIssuedAt()
      .setExpirationTime("5m")
      .sign(privateKey);

    const verified = await verifyAccessToken(validToken);
    assert.equal(verified.subjectId, subjectId);

    const wrongAudience = await new SignJWT({ role: "authenticated" })
      .setProtectedHeader({ alg: "ES256", kid: "local-test-key" })
      .setSubject(subjectId)
      .setIssuer(issuer)
      .setAudience("other")
      .setIssuedAt()
      .setExpirationTime("5m")
      .sign(privateKey);
    await assert.rejects(verifyAccessToken(wrongAudience), AuthenticationError);

    const wrongIssuer = await new SignJWT({ role: "authenticated" })
      .setProtectedHeader({ alg: "ES256", kid: "local-test-key" })
      .setSubject(subjectId)
      .setIssuer("http://127.0.0.1/other-auth")
      .setAudience("authenticated")
      .setIssuedAt()
      .setExpirationTime("5m")
      .sign(privateKey);
    await assert.rejects(verifyAccessToken(wrongIssuer), AuthenticationError);

    const expiredToken = await new SignJWT({ role: "authenticated" })
      .setProtectedHeader({ alg: "ES256", kid: "local-test-key" })
      .setSubject(subjectId)
      .setIssuer(issuer)
      .setAudience("authenticated")
      .setIssuedAt(Math.floor(Date.now() / 1000) - 120)
      .setExpirationTime(Math.floor(Date.now() / 1000) - 60)
      .sign(privateKey);
    await assert.rejects(verifyAccessToken(expiredToken), AuthenticationError);

    const wrongSubject = await new SignJWT({ role: "authenticated" })
      .setProtectedHeader({ alg: "ES256", kid: "local-test-key" })
      .setSubject("not-a-uuid")
      .setIssuer(issuer)
      .setAudience("authenticated")
      .setIssuedAt()
      .setExpirationTime("5m")
      .sign(privateKey);
    await assert.rejects(verifyAccessToken(wrongSubject), AuthenticationError);

    const anonymousRole = await new SignJWT({ role: "anon" })
      .setProtectedHeader({ alg: "ES256", kid: "local-test-key" })
      .setSubject(subjectId)
      .setIssuer(issuer)
      .setAudience("authenticated")
      .setIssuedAt()
      .setExpirationTime("5m")
      .sign(privateKey);
    await assert.rejects(verifyAccessToken(anonymousRole), AuthenticationError);
  } finally {
    await new Promise<void>((resolve, reject) =>
      server.close((error) => (error ? reject(error) : resolve())),
    );
    if (oldUrl === undefined) {
      delete process.env.SUPABASE_URL;
    } else {
      process.env.SUPABASE_URL = oldUrl;
    }
    if (oldSecret === undefined) {
      delete process.env.SUPABASE_JWT_SECRET;
    } else {
      process.env.SUPABASE_JWT_SECRET = oldSecret;
    }
    if (oldNodeEnv === undefined) {
      delete process.env.NODE_ENV;
    } else {
      process.env.NODE_ENV = oldNodeEnv;
    }
  }
});

test("tenant transaction requires a valid signing key before reaching PostgreSQL", async () => {
  const { withTenantTransaction } = await import(
    "../src/lib/security/tenant-transaction.ts"
  );
  const oldKey = process.env.TENANT_CONTEXT_SIGNING_KEY;
  delete process.env.TENANT_CONTEXT_SIGNING_KEY;
  try {
    await assert.rejects(
      withTenantTransaction(
        {
          subjectId,
          tenantId: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
        },
        async () => null,
      ),
      /TENANT_CONTEXT_SIGNING_KEY/,
    );
  } finally {
    if (oldKey === undefined) {
      delete process.env.TENANT_CONTEXT_SIGNING_KEY;
    } else {
      process.env.TENANT_CONTEXT_SIGNING_KEY = oldKey;
    }
  }
});
