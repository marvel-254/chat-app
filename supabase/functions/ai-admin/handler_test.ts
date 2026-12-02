import { strictEqual } from "node:assert";
import {
  createAiAdminHandler,
  type AiAdminDependencies,
} from "./handler.ts";

const userId = "10000000-0000-4000-8000-000000000001";
const adminEmail = "kipkiruigideon890@gmail.com";
const nonAdminEmail = "other@example.com";

function makeHandler(overrides: Partial<AiAdminDependencies> = {}) {
  const calls = {
    authorize: [] as boolean[],
    providers: 0,
    creates: [] as any[],
    updates: [] as { providerId: string; input: Record<string, unknown> }[],
    deletes: [] as string[],
    resets: [] as string[],
  };
  const dependencies: AiAdminDependencies = {
    async authenticate(token) {
      if (token === "valid-admin-token") return { id: userId, email: adminEmail };
      if (token === "valid-user-token") return { id: userId, email: nonAdminEmail };
      return null;
    },
    async isAuthorizedAdmin(email: string | null) {
      return email === adminEmail;
    },
    async listProviders() {
      calls.providers++;
      return {
        providers: [
          {
            id: "10000000-0000-4000-8000-000000000001",
            provider: "dahl",
            name: "Dahl Inference",
            endpoint_url: "https://inference.dahl.global/v1/chat/completions",
            model_name: "MiniMaxAI/MiniMax-M2.7",
            enabled: true,
            quota_limit: 10000,
            quota_used: 123,
            priority: 10,
            config: { temperature: 0.7 },
            created_at: "2026-01-01T00:00:00.000Z",
            updated_at: "2026-01-01T00:00:00.000Z",
            has_key: true,
          },
        ],
        recent_usage: [],
      };
    },
    async createProvider(_token, input) {
      calls.creates.push(input);
      return {
        id: "20000000-0000-4000-8000-000000000002",
        ...input,
        enabled: input.enabled ?? true,
        quota_used: 0,
        created_at: new Date().toISOString(),
        has_key: true,
      };
    },
    async updateProvider(_token, providerId, input) {
      calls.updates.push({ providerId, input });
      return {
        id: providerId,
        provider: "dahl",
        name: input.name ?? "Dahl Inference",
        endpoint_url: input.endpointUrl ?? "https://inference.dahl.global/v1/chat/completions",
        model_name: input.modelName ?? "MiniMaxAI/MiniMax-M2.7",
        enabled: input.enabled ?? true,
        quota_limit: input.quotaLimit ?? 10000,
        quota_used: 123,
        priority: input.priority ?? 100,
        config: input.config ?? {},
        updated_at: new Date().toISOString(),
        has_key: true,
      };
    },
    async deleteProvider(_token, providerId) {
      calls.deletes.push(providerId);
      return { deleted: true, provider_id: providerId };
    },
    async resetQuota(_token, providerId) {
      calls.resets.push(providerId);
      return { quota_reset: true, provider_id: providerId };
    },
    ...overrides,
  };
  return { handler: createAiAdminHandler(dependencies), calls };
}

function request(path: string, body?: unknown, token = "valid-admin-token") {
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
  strictEqual((await handler(request("/providers", undefined, ""))).status, 401);
  strictEqual((await handler(request("/providers", undefined, "invalid"))).status, 401);
});

Deno.test("non-admins cannot access provider management", async () => {
  const { handler } = makeHandler();

  strictEqual((await handler(request("/providers", undefined, "valid-user-token"))).status, 403);
  strictEqual((await handler(request("/providers/create", { provider: "dahl", name: "Test", endpointUrl: "https://x", modelName: "m", apiKey: "x".repeat(16) }, "valid-user-token"))).status, 403);
});

Deno.test("admin can list providers", async () => {
  const { handler, calls } = makeHandler();
  const response = await handler(request("/providers"));
  strictEqual(response.status, 200);
  strictEqual(calls.providers, 1);

  const body = await response.json();
  strictEqual(Array.isArray(body.providers), true);
  strictEqual(body.providers.length, 1);
  strictEqual(body.providers[0].provider, "dahl");
});

Deno.test("admin can create provider", async () => {
  const { handler, calls } = makeHandler();
  const response = await handler(request("/providers/create", {
    provider: "dahl",
    name: "New Dahl",
    endpointUrl: "https://inference.dahl.global/v1/chat/completions",
    modelName: "MiniMaxAI/MiniMax-M2.7",
    apiKey: "test-key-1234567890123456",
    enabled: true,
    quotaLimit: 5000,
    priority: 50,
  }));
  strictEqual(response.status, 200);
  strictEqual(calls.creates.length, 1);
  strictEqual(calls.creates[0].provider, "dahl");
  strictEqual(calls.creates[0].quotaLimit, 5000);
});

Deno.test("admin can update provider", async () => {
  const { handler, calls } = makeHandler();
  const response = await handler(request("/providers/update", {
    providerId: "10000000-0000-4000-8000-000000000001",
    enabled: false,
    quotaLimit: 20000,
  }));
  strictEqual(response.status, 200);
  strictEqual(calls.updates.length, 1);
  strictEqual(calls.updates[0].providerId, "10000000-0000-4000-8000-000000000001");
  strictEqual(calls.updates[0].input.enabled, false);
  strictEqual(calls.updates[0].input.quotaLimit, 20000);
});

Deno.test("admin can delete provider", async () => {
  const { handler, calls } = makeHandler();
  const response = await handler(request("/providers/delete", {
    providerId: "10000000-0000-4000-8000-000000000001",
  }));
  strictEqual(response.status, 200);
  strictEqual(calls.deletes.length, 1);
});

Deno.test("admin can reset quota", async () => {
  const { handler, calls } = makeHandler();
  const response = await handler(request("/providers/reset-quota", {
    providerId: "10000000-0000-4000-8000-000000000001",
  }));
  strictEqual(response.status, 200);
  strictEqual(calls.resets.length, 1);
});

Deno.test("create provider rejects invalid input", async () => {
  const { handler } = makeHandler();
  // Missing required fields
  strictEqual((await handler(request("/providers/create", {
    name: "Test",
    endpointUrl: "https://x",
    modelName: "m",
    apiKey: "x".repeat(16),
  }))).status, 400);
  // Invalid endpoint
  strictEqual((await handler(request("/providers/create", {
    provider: "dahl",
    name: "Test",
    endpointUrl: "not-a-url",
    modelName: "m",
    apiKey: "x".repeat(16),
  }))).status, 400);
  // Key too short
  strictEqual((await handler(request("/providers/create", {
    provider: "dahl",
    name: "Test",
    endpointUrl: "https://x",
    modelName: "m",
    apiKey: "short",
  }))).status, 400);
});
