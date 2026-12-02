const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
};

const absoluteMaxBodyBytes = 131072;
const absoluteMaxMessages = 80;
const absoluteMaxMessageCharacters = 16000;

export interface ChatMessage {
  role: "user" | "assistant";
  content: string;
}

export interface SavedConversation {
  ownerId: string;
  title: string;
  messages: ChatMessage[];
}

export type ProviderMessage = {
  role: "system" | "user" | "assistant";
  content: string;
};

export interface ProviderConfig {
  id: string;
  provider: string;
  name: string;
  endpoint_url: string;
  model_name: string;
  api_key: string;
  config: Record<string, unknown>;
}

export interface ChatDependencies {
  authenticate(token: string): Promise<{ id: string } | null>;
  reserveTurn(
    userId: string,
    conversationId: string,
    saveHistory: boolean,
  ): Promise<unknown>;
  settleTurn(reservationId: string, succeeded: boolean): Promise<unknown>;
  getProviderConfig(): Promise<ProviderConfig | null>;
  loadSavedConversation(
    userId: string,
    conversationId: string,
  ): Promise<SavedConversation | null>;
  persistTurn(
    userId: string,
    conversationId: string,
    reservationId: string,
    messages: ChatMessage[],
    title: string,
  ): Promise<void>;
  complete(
    config: ProviderConfig,
    messages: Array<{ role: "system" | "user" | "assistant"; content: string }>,
    maxOutputTokens: number,
    maxOutputCharacters: number,
    timeoutMs: number,
  ): Promise<string>;
  recordUsage(providerId: string, succeeded: boolean): Promise<void>;
}

interface RuntimeLimits {
  rateRemaining: number;
  conversationRemaining: number;
  dailyRemaining: number;
  rateResetAt: string | null;
  dailyResetAt: string | null;
  maxRequestBytes: number;
  maxMessageCharacters: number;
  maxContextMessages: number;
  maxOutputTokens: number;
  maxOutputCharacters: number;
  requestTimeoutMs: number;
}

class ChatRequestError extends Error {
  readonly status: number;
  readonly code: string;

  constructor(
    status: number,
    code: string,
    message: string,
  ) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

function reply(status: number, body: unknown): Response {
  return Response.json(body, { status, headers: corsHeaders });
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

async function readJson(request: Request): Promise<{
  body: Record<string, unknown>;
  byteLength: number;
}> {
  const declaredLength = Number(request.headers.get("Content-Length") ?? 0);
  if (Number.isFinite(declaredLength) && declaredLength > absoluteMaxBodyBytes) {
    throw new Error("Request body too large");
  }
  const reader = request.body?.getReader();
  if (!reader) throw new Error("Request body required");

  const chunks: Uint8Array[] = [];
  let byteLength = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    byteLength += value.byteLength;
    if (byteLength > absoluteMaxBodyBytes) {
      await reader.cancel();
      throw new Error("Request body too large");
    }
    chunks.push(value);
  }

  const bytes = new Uint8Array(byteLength);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  const value: unknown = JSON.parse(new TextDecoder().decode(bytes));
  if (!isRecord(value)) throw new Error("Invalid request body");
  return { body: value, byteLength };
}

function readMessages(value: unknown): ChatMessage[] | null {
  if (!Array.isArray(value) || value.length === 0 || value.length > absoluteMaxMessages) {
    return null;
  }
  const messages: ChatMessage[] = [];
  let contentLength = 0;
  for (let index = 0; index < value.length; index++) {
    const entry = value[index];
    if (!isRecord(entry)) return null;
    const expectedRole = index % 2 === 0 ? "user" : "assistant";
    if (entry.role !== expectedRole || typeof entry.content !== "string") return null;
    const characters = Array.from(entry.content).length;
    if (
      entry.content.trim().length === 0 ||
      characters > absoluteMaxMessageCharacters
    ) return null;
    contentLength += characters;
    if (contentLength > absoluteMaxBodyBytes) return null;
    messages.push({ role: expectedRole, content: entry.content });
  }
  if (messages.at(-1)?.role !== "user") return null;
  return messages;
}

function parseLimits(value: unknown): RuntimeLimits | null {
  if (!isRecord(value) || !isRecord(value.limits)) return null;
  const limits = value.limits;
  const requiredNumbers = [
    "rateRemaining",
    "conversationRemaining",
    "dailyRemaining",
    "maxRequestBytes",
    "maxMessageCharacters",
    "maxContextMessages",
    "maxOutputTokens",
    "maxOutputCharacters",
    "requestTimeoutMs",
  ] as const;
  for (const key of requiredNumbers) {
    if (!Number.isSafeInteger(limits[key]) || (limits[key] as number) < 0) {
      return null;
    }
  }
  if (
    limits.maxRequestBytes as number > absoluteMaxBodyBytes ||
    limits.maxMessageCharacters as number > absoluteMaxMessageCharacters ||
    limits.maxContextMessages as number > absoluteMaxMessages ||
    (limits.maxRequestBytes as number) < 1024 ||
    (limits.maxMessageCharacters as number) < 1 ||
    (limits.maxContextMessages as number) < 1 ||
    (limits.maxOutputTokens as number) < 1 ||
    (limits.maxOutputTokens as number) > 4096 ||
    (limits.maxOutputCharacters as number) < 1 ||
    (limits.maxOutputCharacters as number) > 16000 ||
    (limits.requestTimeoutMs as number) < 1000 ||
    (limits.requestTimeoutMs as number) > 120000
  ) return null;

  return {
    rateRemaining: limits.rateRemaining as number,
    conversationRemaining: limits.conversationRemaining as number,
    dailyRemaining: limits.dailyRemaining as number,
    rateResetAt: typeof limits.rateResetAt === "string" ? limits.rateResetAt : null,
    dailyResetAt: typeof limits.dailyResetAt === "string" ? limits.dailyResetAt : null,
    maxRequestBytes: limits.maxRequestBytes as number,
    maxMessageCharacters: limits.maxMessageCharacters as number,
    maxContextMessages: limits.maxContextMessages as number,
    maxOutputTokens: limits.maxOutputTokens as number,
    maxOutputCharacters: limits.maxOutputCharacters as number,
    requestTimeoutMs: limits.requestTimeoutMs as number,
  };
}

function publicLimits(limits: RuntimeLimits): Record<string, unknown> {
  return {
    rateRemaining: limits.rateRemaining,
    conversationRemaining: limits.conversationRemaining,
    dailyRemaining: limits.dailyRemaining,
    rateResetAt: limits.rateResetAt,
    dailyResetAt: limits.dailyResetAt,
  };
}

function errorForQuota(reason: string): { status: number; code: string; message: string } {
  switch (reason) {
    case "rate_limit":
      return {
        status: 429,
        code: reason,
        message: "You're sending messages too quickly. Try again shortly.",
      };
    case "conversation_limit":
      return {
        status: 429,
        code: reason,
        message: "This conversation reached its turn limit. Start a new chat to continue.",
      };
    case "daily_limit":
      return {
        status: 429,
        code: reason,
        message: "You've reached today's chat allowance. Try again after the daily reset.",
      };
    case "conversation_unavailable":
      return {
        status: 404,
        code: reason,
        message: "Conversation unavailable.",
      };
    default:
      return {
        status: 503,
        code: "quota_unavailable",
        message: "Chat usage limits are temporarily unavailable.",
      };
  }
}

const systemMessage =
  "You are Bestie, BRO's AI companion. Be helpful, warm, and concise. You cannot access BRO accounts, messages outside this conversation, or perform actions. Do not claim otherwise.";

export function createAiChatHandler(deps: ChatDependencies) {
  return async (request: Request): Promise<Response> => {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders });
    }
    if (request.method !== "POST") {
      return reply(405, { error: "Method not allowed." });
    }

    let parsed: { body: Record<string, unknown>; byteLength: number };
    try {
      parsed = await readJson(request);
    } catch (_) {
      return reply(400, { error: "Send a valid, bounded chat request." });
    }

    const { body, byteLength } = parsed;
    if (
      typeof body.conversationId !== "string" ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
        .test(body.conversationId) ||
      typeof body.saveHistory !== "boolean"
    ) {
      return reply(400, { error: "Conversation details are invalid." });
    }
    const submittedMessages = readMessages(body.messages);
    if (!submittedMessages) {
      return reply(400, {
        error: "Messages must alternate between user and assistant and end with your message.",
      });
    }

    const authorization = request.headers.get("Authorization");
    if (!authorization?.startsWith("Bearer ")) {
      return reply(401, { error: "Sign in to chat with Bestie." });
    }
    const token = authorization.slice(7).trim();
    if (!token) return reply(401, { error: "Sign in to chat with Bestie." });

    let identity: { id: string } | null;
    try {
      identity = await deps.authenticate(token);
    } catch (_) {
      return reply(503, { error: "Chat is temporarily unavailable." });
    }
    if (!identity) return reply(401, { error: "Your session is invalid. Sign in again." });

    const conversationId = body.conversationId;
    const saveHistory = body.saveHistory;

    let reservation: unknown;
    try {
      reservation = await deps.reserveTurn(identity.id, conversationId, saveHistory);
    } catch (_) {
      return reply(503, { error: "Chat usage limits are temporarily unavailable." });
    }
    if (!isRecord(reservation) || typeof reservation.allowed !== "boolean") {
      return reply(503, { error: "Chat usage limits are temporarily unavailable." });
    }
    const limits = parseLimits(reservation);
    if (!limits) return reply(503, { error: "Chat usage limits are temporarily unavailable." });
    if (!reservation.allowed) {
      const error = errorForQuota(
        typeof reservation.reason === "string" ? reservation.reason : "unknown",
      );
      return reply(error.status, {
        error: error.message,
        code: error.code,
        limits: publicLimits(limits),
      });
    }

    const reservationId = reservation.reservationId;
    if (typeof reservationId !== "string" || !reservationId) {
      return reply(503, { error: "Chat usage limits are temporarily unavailable." });
    }

    let savedConversation: SavedConversation | null = null;
    if (saveHistory) {
      try {
        savedConversation = await deps.loadSavedConversation(
          identity.id,
          conversationId,
        );
      } catch (_) {
        try {
          await deps.settleTurn(reservationId, false);
        } catch (_) {}
        return reply(503, { error: "Saved chat history is temporarily unavailable." });
      }
      if (savedConversation && savedConversation.ownerId !== identity.id) {
        try {
          await deps.settleTurn(reservationId, false);
        } catch (_) {}
        return reply(404, { error: "Conversation unavailable." });
      }
    }

    let providerSucceeded = false;
    try {
      if (
        byteLength > limits.maxRequestBytes ||
        submittedMessages.length > limits.maxContextMessages ||
        submittedMessages.some((message) =>
          Array.from(message.content).length > limits.maxMessageCharacters
        )
      ) {
        throw new ChatRequestError(
          413,
          "request_too_large",
          "This message or conversation is too long. Shorten it and try again.",
        );
      }

      const latestUserMessage = submittedMessages.at(-1)!;
      let contextMessages = submittedMessages;
      let messagesToPersist: ChatMessage[] = [];
      let title = submittedMessages.find((message) => message.role === "user")!
        .content.slice(0, 120).trim();

      if (saveHistory && savedConversation) {
        const history = readMessagesForStorage(savedConversation.messages);
        if (
          !history ||
          (history.length > 0 && history.at(-1)?.role !== "assistant")
        ) {
          throw new ChatRequestError(
            409,
            "conversation_unavailable",
            "Conversation unavailable.",
          );
        }
        if (history.length === 0) {
          messagesToPersist = [...submittedMessages];
        } else {
          contextMessages = [...history, latestUserMessage];
          messagesToPersist = [latestUserMessage];
          title = savedConversation.title || title;
        }
      } else if (saveHistory) {
        messagesToPersist = [...submittedMessages];
      }

      if (contextMessages.length > limits.maxContextMessages) {
        throw new ChatRequestError(
          413,
          "context_too_large",
          "This conversation reached its context limit. Start a new chat to continue.",
        );
      }

      const providerConfig = await deps.getProviderConfig();
      if (!providerConfig) {
        throw new ChatRequestError(
          503,
          "provider_not_configured",
          "Bestie is temporarily unavailable.",
        );
      }

      const assistantContent = await deps.complete(
        providerConfig,
        [{ role: "system", content: systemMessage }, ...contextMessages],
        limits.maxOutputTokens,
        limits.maxOutputCharacters,
        limits.requestTimeoutMs,
      );
      providerSucceeded = true;
      try {
        await deps.recordUsage(providerConfig.id, true);
      } catch (_) {
        // Usage recording failure should not block the chat response
      }
      const assistantMessage: ChatMessage = {
        role: "assistant",
        content: assistantContent,
      };

      if (saveHistory) {
        await deps.persistTurn(
          identity.id,
          conversationId,
          reservationId,
          [...messagesToPersist, assistantMessage],
          title,
        );
      }

      const settled = await deps.settleTurn(reservationId, true);
      const settledLimits = parseLimits(settled) ?? limits;
      return reply(200, {
        assistantMessage: assistantContent,
        conversationId,
        saved: saveHistory,
        limits: publicLimits(settledLimits),
      });
    } catch (error) {
      try {
        await deps.settleTurn(reservationId, providerSucceeded);
      } catch (_) {}
      if (error instanceof ChatRequestError) {
        return reply(error.status, { error: error.message, code: error.code });
      }
      const failureKind = error instanceof Error
        ? (error as Error & { kind?: unknown }).kind
        : null;
      if (failureKind === "timeout") {
        return reply(504, {
          error: "Bestie took too long to respond. Please try again.",
          code: "upstream_timeout",
        });
      }
      return reply(
        providerSucceeded || failureKind === "configuration" ? 503 : 502,
        {
          error: providerSucceeded
            ? "Your reply could not be saved. Please try again later."
            : "Bestie could not complete that request. Please try again.",
          code: providerSucceeded ? "save_failed" : "provider_unavailable",
        },
      );
    }
  };
}

function readMessagesForStorage(value: unknown): ChatMessage[] | null {
  if (!Array.isArray(value) || value.length > absoluteMaxMessages) {
    return null;
  }
  const messages: ChatMessage[] = [];
  for (let index = 0; index < value.length; index++) {
    const message = value[index];
    const expectedRole = index % 2 === 0 ? "user" : "assistant";
    if (
      !isRecord(message) ||
      message.role !== expectedRole ||
      typeof message.content !== "string" ||
      message.content.trim().length === 0 ||
      Array.from(message.content).length > absoluteMaxMessageCharacters
    ) return null;
    messages.push({ role: expectedRole, content: message.content });
  }
  return messages;
}