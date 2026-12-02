export const DEFAULT_DAHL_MODEL = "MiniMaxAI/MiniMax-M2.7";

const allowedModels = new Set([DEFAULT_DAHL_MODEL]);
const endpoint = "https://inference.dahl.global/v1/chat/completions";
const maxResponseBytes = 128 * 1024;

export type ProviderMessage = {
  role: "system" | "user" | "assistant";
  content: string;
};

export class DahlProviderError extends Error {
  readonly kind: "configuration" | "timeout" | "unavailable" | "invalid_response";

  constructor(kind: "configuration" | "timeout" | "unavailable" | "invalid_response") {
    super(kind);
    this.kind = kind;
  }
}

async function boundedJson(response: Response): Promise<unknown> {
  const reader = response.body?.getReader();
  if (!reader) throw new DahlProviderError("invalid_response");
  const chunks: Uint8Array[] = [];
  let length = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    length += value.byteLength;
    if (length > maxResponseBytes) {
      await reader.cancel();
      throw new DahlProviderError("invalid_response");
    }
    chunks.push(value);
  }

  const bytes = new Uint8Array(length);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  try {
    return JSON.parse(new TextDecoder().decode(bytes));
  } catch (_) {
    throw new DahlProviderError("invalid_response");
  }
}

export function createDahlCompleter(
  model: string,
  fetcher: typeof fetch = fetch,
) {
  if (!allowedModels.has(model)) throw new DahlProviderError("configuration");

  return async (
    providerKey: string,
    messages: ProviderMessage[],
    maxOutputTokens: number,
    maxOutputCharacters: number,
    timeoutMs: number,
  ): Promise<string> => {
    let response: Response;
    try {
      response = await fetcher(endpoint, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${providerKey}`,
          "Content-Type": "application/json",
          Accept: "application/json",
        },
        body: JSON.stringify({
          model,
          messages,
          stream: false,
          max_tokens: maxOutputTokens,
          temperature: 0.7,
        }),
        signal: AbortSignal.timeout(timeoutMs),
      });
    } catch (error) {
      if (
        error instanceof Error &&
        (error.name === "TimeoutError" || error.name === "AbortError")
      ) throw new DahlProviderError("timeout");
      throw new DahlProviderError("unavailable");
    }

    if (!response.ok) {
      try {
        await response.body?.cancel();
      } catch (_) {}
      throw new DahlProviderError("unavailable");
    }

    let payload: unknown;
    try {
      payload = await boundedJson(response);
    } catch (error) {
      if (
        error instanceof Error &&
        (error.name === "TimeoutError" || error.name === "AbortError")
      ) throw new DahlProviderError("timeout");
      throw error;
    }
    if (!isRecord(payload) || !Array.isArray(payload.choices)) {
      throw new DahlProviderError("invalid_response");
    }
    const firstChoice = payload.choices[0];
    if (!isRecord(firstChoice) || !isRecord(firstChoice.message)) {
      throw new DahlProviderError("invalid_response");
    }
    const content = firstChoice.message.content;
    if (
      typeof content !== "string" ||
      content.trim().length === 0 ||
      Array.from(content).length > maxOutputCharacters
    ) throw new DahlProviderError("invalid_response");
    return content;
  };
}

export function createGenericCompleter(
  endpoint: string,
  model: string,
  fetcher: typeof fetch = fetch,
) {
  const maxResponseBytes = 128 * 1024;

  return async (
    providerKey: string,
    messages: ProviderMessage[],
    maxOutputTokens: number,
    maxOutputCharacters: number,
    timeoutMs: number,
  ): Promise<string> => {
    let response: Response;
    try {
      response = await fetcher(endpoint, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${providerKey}`,
          "Content-Type": "application/json",
          Accept: "application/json",
        },
        body: JSON.stringify({
          model,
          messages,
          stream: false,
          max_tokens: maxOutputTokens,
          temperature: 0.7,
        }),
        signal: AbortSignal.timeout(timeoutMs),
      });
    } catch (error) {
      if (
        error instanceof Error &&
        (error.name === "TimeoutError" || error.name === "AbortError")
      ) throw new DahlProviderError("timeout");
      throw new DahlProviderError("unavailable");
    }

    if (!response.ok) {
      try {
        await response.body?.cancel();
      } catch (_) {}
      throw new DahlProviderError("unavailable");
    }

    let payload: unknown;
    try {
      payload = await boundedJson(response);
    } catch (error) {
      if (
        error instanceof Error &&
        (error.name === "TimeoutError" || error.name === "AbortError")
      ) throw new DahlProviderError("timeout");
      throw error;
    }
    if (!isRecord(payload) || !Array.isArray(payload.choices)) {
      throw new DahlProviderError("invalid_response");
    }
    const firstChoice = payload.choices[0];
    if (!isRecord(firstChoice) || !isRecord(firstChoice.message)) {
      throw new DahlProviderError("invalid_response");
    }
    const content = firstChoice.message.content;
    if (
      typeof content !== "string" ||
      content.trim().length === 0 ||
      Array.from(content).length > maxOutputCharacters
    ) throw new DahlProviderError("invalid_response");
    return content;
  };
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}