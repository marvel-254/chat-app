import { strictEqual } from "node:assert";
import {
  createAiAdminHandler,
  type AiAdminDependencies,
} from "./handler.ts";

const userId = "10000000-0000-4000-8000-000000000001";
const fixtureKey = "fixture-provider-key-never-return";
const rotatedAt = "2026-11-29T18:00:00.000Z";

function makeHandler(overrides: Partial<AiAdminDependencies> = {}) {
  const calls = {
    authorize: [] as boolean[],
    rotations: [] as string[],
    statuses: 0,
  };
  const dependencies: AiAdminDependencies = {
    async authenticate(token) {
      return token === "valid-user-token" ? { id: userId } : null;
    },
    async authorize(_token, _id, requireAal2) {
      calls.authorize.push(requireAal2);
      return true;
    },
    async getStatus() {
      calls.statuses++;
      return {
        provider: {
          name: "inference.dahl.global",
          configured: true,
          activeVersion: 3,
          rotatedAt,
          connectivity: "healthy",
          secret: fixtureKey,
        },
        rotationHistory: [{ version: 3, rotatedAt, secret: fixtureKey }],
        providerKey: fixtureKey,
        metrics: {
          periodDays: 7,
          requests: 12,
          successes: 10,
          errors: 1,
          limitHits: 1,
          prompt: fixtureKey,
        },
      };
    },
    async rotateKey(_token, id, providerKey) {
      strictEqual(id, userId);
      calls.rotations.push(providerKey);
      return { version: 4, rotatedAt, providerKey };
    },
    ...overrides,
  };
  return { handler: createAiAdminHandler(dependencies), calls };
}

function request(path: string, body?: unknown, token = "valid-user-token") {
  return new Request(`https://example.test/functions/v1/ai-admin${path}`, {
    method: body === undefined ? "GET" : "POST",
    headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...(body === undefined ? {} : { "Content-Type": "application/json" }),
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
}

Deno.test("admin operations reject missing and invalid sessions", async () => {
  const { handler } = makeHandler();
  strictEqual((await handler(request("/status", undefined, ""))).status, 401);
  strictEqual((await handler(request("/status", undefined, "invalid"))).status, 401);
});

Deno.test("non-operators cannot read system status", async () => {
  const { handler, calls } = makeHandler({
    async authorize() {
      return false;
    },
  });
  strictEqual((await handler(request("/status"))).status, 403);
  strictEqual(calls.statuses, 0);
});

Deno.test("non-operators and non-AAL2 operators cannot reach sensitive actions", async () => {
  const { handler, calls } = makeHandler({
    async authorize(_token, _id, requireAal2) {
      calls.authorize.push(requireAal2);
      return !requireAal2;
    },
  });
  strictEqual((await handler(request("/status"))).status, 200);
  const denied = await handler(
    request("/keys/rotate", { providerKey: fixtureKey }),
  );
  strictEqual(denied.status, 403);
  strictEqual(calls.rotations.length, 0);
  strictEqual(calls.authorize[1], true);
});

Deno.test("preflight requests return an empty successful response", async () => {
  const { handler } = makeHandler();
  const response = await handler(
    new Request("https://example.test/functions/v1/ai-admin", { method: "OPTIONS" }),
  );
  strictEqual(response.status, 204);
  strictEqual(response.body, null);
});

Deno.test("status and rotation responses never return provider key material", async () => {
  const { handler, calls } = makeHandler();
  const status = await handler(request("/status"));
  const statusBody = await status.text();
  strictEqual(status.status, 200);
  strictEqual(statusBody.includes(fixtureKey), false);
  strictEqual(statusBody.includes("healthy"), false);

  const rotated = await handler(
    request("/keys/rotate", { providerKey: fixtureKey, userId: "attacker" }),
  );
  const rotatedBody = await rotated.text();
  strictEqual(rotated.status, 200);
  strictEqual(rotatedBody.includes(fixtureKey), false);
  strictEqual(rotatedBody.includes("providerKey"), false);
  strictEqual(calls.rotations.length, 1);
  strictEqual(calls.rotations[0], fixtureKey);
});

Deno.test("invalid or oversized provider keys are not sent for rotation", async () => {
  const { handler, calls } = makeHandler();
  const invalid = await handler(request("/keys/rotate", { providerKey: "short" }));
  strictEqual(invalid.status, 400);
  const oversized = await handler(
    request("/keys/rotate", { providerKey: "k".repeat(20_000) }),
  );
  strictEqual(oversized.status, 400);
  strictEqual(calls.rotations.length, 0);
});