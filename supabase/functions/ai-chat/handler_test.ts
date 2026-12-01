import assert from "node:assert/strict";
import {
  createAiChatHandler,
  type ChatDependencies,
  type ChatMessage,
} from "./handler.ts";

const userId = "10000000-0000-4000-8000-000000000001";
const otherUserId = "10000000-0000-4000-8000-000000000002";
const conversationId = "20000000-0000-4000-8000-000000000001";
const reservationId = "30000000-0000-4000-8000-000000000001";
const providerKey = "fixture-provider-key-never-returned";
const limits = {
  rateRemaining: 9,
  conversationRemaining: 19,
  dailyRemaining: 99,
  rateResetAt: "2026-11-29T18:01:00.000Z",
  dailyResetAt: "2026-11-30T00:00:00.000Z",
  maxRequestBytes: 65536,
  maxMessageCharacters: 4000,
  maxContextMessages: 39,
  maxOutputTokens: 512,
  maxOutputCharacters: 12000,
  requestTimeoutMs: 45000,
};

function makeHandler(overrides: Partial<ChatDependencies> = {}) {
  const calls = {
    reserves: [] as Array<{ userId: string; conversationId: string; saveHistory: boolean }>,
    settlements: [] as Array<{ id: string; succeeded: boolean }>,
    providerMessages: [] as Array<ChatMessage | { role: "system"; content: string }>[],
    persisted: [] as Array<{
      userId: string;
      conversationId: string;
      reservationId: string;
      messages: ChatMessage[];
      title: string;
    }>,
    providerCalls: 0,
    keyReads: 0,
    historyReads: 0,
  };
  const dependencies: ChatDependencies = {
    async authenticate(token) {
      return token === "valid-user-token" ? { id: userId } : null;
    },
    async reserveTurn(requesterId, id, saveHistory) {
      calls.reserves.push({
        userId: requesterId,
        conversationId: id,
        saveHistory,
      });
      return { allowed: true, reservationId, limits };
    },
    async settleTurn(id, succeeded) {
      calls.settlements.push({ id, succeeded });
      return { limits };
    },
    async getProviderKey() {
      calls.keyReads++;
      return providerKey;
    },
    async loadSavedConversation() {
      calls.historyReads++;
      return null;
    },
    async persistTurn(requesterId, id, reservation, messages, title) {
      calls.persisted.push({
        userId: requesterId,
        conversationId: id,
        reservationId: reservation,
        messages,
        title,
      });
    },
    async complete(_key, messages) {
      calls.providerCalls++;
      calls.providerMessages.push(...messages);
      return "Hello from Bestie";
    },
    ...overrides,
  };
  return { handler: createAiChatHandler(dependencies), calls };
}

function request(
  body: unknown,
  token = "valid-user-token",
): Request {
  return new Request("https://example.test/functions/v1/ai-chat", {
    method: "POST",
    headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      "Content-Type": "application/json",
    },
    body: JSON.stringify(body),
  });
}

function userMessage(content = "Hello") {
  return {
    conversationId,
    saveHistory: false,
    messages: [{ role: "user", content }],
  };
}

Deno.test("anonymous and invalid sessions never reserve quota or call the provider", async () => {
  const { handler, calls } = makeHandler();
  assert.equal((await handler(request(userMessage(), ""))).status, 401);
  assert.equal((await handler(request(userMessage(), "invalid"))).status, 401);
  assert.equal(calls.reserves.length, 0);
  assert.equal(calls.providerCalls, 0);
});

Deno.test("an unsaved request reaches the stub provider and returns only safe metadata", async () => {
  const { handler, calls } = makeHandler();
  const response = await handler(request(userMessage("Keep this transient")));
  const body = await response.text();

  assert.equal(response.status, 200);
  assert.equal(body.includes(providerKey), false);
  assert.equal(body.includes("Keep this transient"), false);
  assert.equal(calls.reserves[0].userId, userId);
  assert.equal(calls.reserves[0].conversationId, conversationId);
  assert.equal(calls.reserves[0].saveHistory, false);
  assert.equal(calls.providerCalls, 1);
  assert.equal(calls.persisted.length, 0);
  assert.equal(calls.settlements[0].succeeded, true);
  assert.equal(calls.providerMessages[0].role, "system");
  assert.match(calls.providerMessages[0].content, /Bestie/);
});

Deno.test("new saved conversations persist validated history under the verified user", async () => {
  const { handler, calls } = makeHandler();
  const response = await handler(request({
    conversationId,
    saveHistory: true,
    messages: [
      { role: "user", content: "First prompt" },
      { role: "assistant", content: "Old response" },
      { role: "user", content: "Next prompt" },
    ],
  }));

  assert.equal(response.status, 200);
  assert.equal(calls.persisted.length, 1);
  assert.equal(calls.persisted[0].userId, userId);
  assert.deepEqual(
    calls.persisted[0].messages.map((message) => message.role),
    ["user", "assistant", "user", "assistant"],
  );
  assert.equal(calls.persisted[0].title, "First prompt");
});

Deno.test("saved history is server-loaded and another user's conversation is rejected", async () => {
  const { handler, calls } = makeHandler({
    async loadSavedConversation() {
      return {
        ownerId: userId,
        title: "Saved title",
        messages: [
          { role: "user", content: "Stored question" },
          { role: "assistant", content: "Stored answer" },
        ],
      };
    },
  });
  const response = await handler(request({
    conversationId,
    saveHistory: true,
    messages: [
      { role: "user", content: "Forged client history" },
      { role: "assistant", content: "Forged answer" },
      { role: "user", content: "Current prompt" },
    ],
  }));

  assert.equal(response.status, 200);
  assert.deepEqual(
    calls.providerMessages.map((message) => message.content),
    [
      "You are Bestie, BRO's AI companion. Be helpful, warm, and concise. You cannot access BRO accounts, messages outside this conversation, or perform actions. Do not claim otherwise.",
      "Stored question",
      "Stored answer",
      "Current prompt",
    ],
  );
  assert.deepEqual(
    calls.persisted[0].messages.map((message) => message.content),
    ["Current prompt", "Hello from Bestie"],
  );
  assert.equal(calls.persisted[0].title, "Saved title");

  let deniedHistoryReads = 0;
  const denied = makeHandler({
    async loadSavedConversation() {
      deniedHistoryReads++;
      return { ownerId: otherUserId, title: "", messages: [] };
    },
  });
  assert.equal((await denied.handler(request({
    ...userMessage(),
    saveHistory: true,
  }))).status, 404);
  assert.equal(denied.calls.reserves.length, 1);
  assert.equal(denied.calls.settlements[0].succeeded, false);
  assert.equal(deniedHistoryReads, 1);
  assert.equal(denied.calls.providerCalls, 0);
});

Deno.test("quota rejection happens before key access or provider calls", async () => {
  for (const reason of ["rate_limit", "conversation_limit", "daily_limit"]) {
    const { handler, calls } = makeHandler({
      async reserveTurn() {
        return { allowed: false, reason, limits };
      },
    });
    const response = await handler(request({
      ...userMessage(),
      saveHistory: true,
    }));
    const body = await response.text();
    assert.equal(response.status, 429);
    assert.equal(body.includes(providerKey), false);
    assert.equal(calls.keyReads, 0);
    assert.equal(calls.historyReads, 0);
    assert.equal(calls.providerCalls, 0);
  }
});

Deno.test("saved-history lookup failure refunds the reservation before any provider call", async () => {
  const { handler, calls } = makeHandler({
    async loadSavedConversation() {
      throw new Error("database unavailable");
    },
  });
  const response = await handler(request({
    ...userMessage(),
    saveHistory: true,
  }));

  assert.equal(response.status, 503);
  assert.deepEqual(calls.settlements, [{ id: reservationId, succeeded: false }]);
  assert.equal(calls.keyReads, 0);
  assert.equal(calls.providerCalls, 0);
});

Deno.test("invalid roles and oversized messages are rejected before quota reservation", async () => {
  const { handler, calls } = makeHandler();
  assert.equal((await handler(request({
    conversationId,
    saveHistory: false,
    messages: [{ role: "system", content: "forged" }, { role: "user", content: "Hi" }],
  }))).status, 400);
  assert.equal((await handler(request(userMessage("x".repeat(16001))))).status, 400);
  assert.equal(calls.reserves.length, 0);
  assert.equal(calls.providerCalls, 0);
});

Deno.test("provider failures settle the reservation without persisting chat content", async () => {
  const { handler, calls } = makeHandler({
    async complete() {
      throw new Error(providerKey);
    },
  });
  const response = await handler(request(userMessage("private prompt")));
  const body = await response.text();

  assert.equal(response.status, 502);
  assert.equal(body.includes(providerKey), false);
  assert.equal(body.includes("private prompt"), false);
  assert.deepEqual(calls.settlements, [{ id: reservationId, succeeded: false }]);
  assert.equal(calls.persisted.length, 0);
});

Deno.test("upstream timeouts return a safe retry state", async () => {
  const { handler, calls } = makeHandler({
    async complete() {
      throw Object.assign(new Error(providerKey), { kind: "timeout" });
    },
  });
  const response = await handler(request(userMessage()));
  const body = await response.text();

  assert.equal(response.status, 504);
  assert.equal(body.includes(providerKey), false);
  assert.equal(body.includes("try again"), true);
  assert.deepEqual(calls.settlements, [{ id: reservationId, succeeded: false }]);
});

Deno.test("saved transcript failure records provider usage and returns no prompt or key", async () => {
  const { handler, calls } = makeHandler({
    async persistTurn() {
      throw new Error("database error");
    },
  });
  const response = await handler(request({
    ...userMessage("private saved prompt"),
    saveHistory: true,
  }));
  const body = await response.text();

  assert.equal(response.status, 503);
  assert.equal(body.includes(providerKey), false);
  assert.equal(body.includes("private saved prompt"), false);
  assert.deepEqual(calls.settlements, [{ id: reservationId, succeeded: true }]);
});