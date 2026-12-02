import assert from "node:assert/strict";
import {
  createDahlCompleter,
  DahlProviderError,
  DEFAULT_DAHL_MODEL,
} from "./dahl_provider.ts";

const providerKey = "fixture-provider-key-never-returned";

Deno.test("Dahl adapter sends bounded OpenAI-compatible requests with the allowlisted model", async () => {
  const captured = {
    url: "" as string,
    headers: null as Headers | null,
    body: null as Record<string, unknown> | null,
  };
  const complete = createDahlCompleter(DEFAULT_DAHL_MODEL, async (input, init) => {
    captured.url = String(input);
    captured.headers = new Headers(init?.headers);
    captured.body = JSON.parse(String(init?.body));
    return Response.json({
      choices: [{ message: { content: "Hello from a fixture" } }],
    });
  });

  const result = await complete(
    providerKey,
    [{ role: "user", content: "fixture prompt" }],
    128,
    2048,
    2000,
  );

  assert.equal(captured.url, "https://inference.dahl.global/v1/chat/completions");
  assert.equal(captured.headers?.get("Authorization"), `Bearer ${providerKey}`);
  assert.deepEqual(captured.body, {
    model: DEFAULT_DAHL_MODEL,
    messages: [{ role: "user", content: "fixture prompt" }],
    stream: false,
    max_tokens: 128,
    temperature: 0.7,
  });
  assert.equal(result, "Hello from a fixture");
  assert.equal(result.includes(providerKey), false);
});

Deno.test("Dahl adapter rejects non-allowlisted models and safely maps upstream errors", async () => {
  assert.throws(
    () => createDahlCompleter("caller-selected-model"),
    (error: unknown) => error instanceof DahlProviderError && error.kind === "configuration",
  );

  const complete = createDahlCompleter(DEFAULT_DAHL_MODEL, async () =>
    new Response("provider-secret-error", { status: 429 })
  );
  await assert.rejects(complete(providerKey, [], 128, 2048, 2000), (error: unknown) => {
    assert.ok(error instanceof DahlProviderError);
    assert.equal(error.kind, "unavailable");
    assert.equal(error.message.includes("provider-secret-error"), false);
    return true;
  });
});

Deno.test("Dahl adapter bounds response parsing and maps timeouts safely", async () => {
  const oversized = createDahlCompleter(DEFAULT_DAHL_MODEL, async () =>
    new Response("x".repeat(256 * 1024 + 1))
  );
  await assert.rejects(oversized(providerKey, [], 128, 2048, 2000), (error: unknown) =>
    error instanceof DahlProviderError && error.kind === "invalid_response"
  );

  const timeout = createDahlCompleter(DEFAULT_DAHL_MODEL, async () => {
    throw new DOMException("fixture timeout", "TimeoutError");
  });
  await assert.rejects(timeout(providerKey, [], 128, 2048, 2000), (error: unknown) =>
    error instanceof DahlProviderError && error.kind === "timeout"
  );
});