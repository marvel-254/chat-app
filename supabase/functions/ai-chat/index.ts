import { createClient } from "npm:@supabase/supabase-js@2.89.0";
import {
  createAiChatHandler,
  type ChatDependencies,
  type ProviderConfig,
  type ProviderMessage,
} from "./handler.ts";
import {
  createGenericCompleter,
  DEFAULT_DAHL_MODEL,
} from "./dahl_provider.ts";

function callerClient(token: string) {
  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!url || !anonKey) throw new Error("Supabase is not configured");
  return createClient(url, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

function serverClient() {
  const url = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceRoleKey) throw new Error("Server database access is unavailable");
  return createClient(url, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

// Select the completer based on provider config from the DB (admin-controlled trust boundary).
async function completeForProvider(
  config: ProviderConfig,
  messages: ProviderMessage[],
  maxOutputTokens: number,
  maxOutputCharacters: number,
  timeoutMs: number,
): Promise<string> {
  // Model and endpoint come from the admin-managed provider_configs table.
  const model = (config.model_name || DEFAULT_DAHL_MODEL) as string;
  const endpoint = config.endpoint_url ||
    "https://inference.dahl.global/v1/chat/completions";

  // Generic OpenAI-compatible completer works for Dahl and other providers.
  const completer = createGenericCompleter(endpoint, model);
  return await completer(
    config.api_key,
    messages,
    maxOutputTokens,
    maxOutputCharacters,
    timeoutMs,
  );
}

const dependencies: ChatDependencies = {
  async authenticate(token) {
    const { data, error } = await callerClient(token).auth.getUser(token);
    if (error || !data.user) return null;
    return { id: data.user.id };
  },
  async reserveTurn(userId, conversationId, saveHistory) {
    const { data, error } = await serverClient().rpc("ai_chat_reserve_turn", {
      p_user_id: userId,
      p_conversation_id: conversationId,
      p_save_history: saveHistory,
    });
    if (error) throw new Error("Usage reservation failed");
    return data;
  },
  async settleTurn(reservationId, succeeded) {
    const { data, error } = await serverClient().rpc("ai_chat_settle_turn", {
      p_reservation_id: reservationId,
      p_succeeded: succeeded,
    });
    if (error) throw new Error("Usage settlement failed");
    return data;
  },
  async getProviderConfig() {
    const { data, error } = await serverClient().rpc("ai_chat_get_provider_config");
    if (error || !data) return null;
    const value = data as Record<string, unknown>;
    if (
      typeof value.id !== "string" ||
      typeof value.provider !== "string" ||
      typeof value.endpoint_url !== "string" ||
      typeof value.model_name !== "string" ||
      typeof value.api_key !== "string"
    ) return null;
    return {
      id: value.id,
      provider: value.provider,
      name: typeof value.name === "string" ? value.name : value.provider,
      endpoint_url: value.endpoint_url,
      model_name: value.model_name,
      api_key: value.api_key,
      config: typeof value.config === "object" && value.config !== null
        ? (value.config as Record<string, unknown>)
        : {},
    };
  },
  async loadSavedConversation(userId, conversationId) {
    const admin = serverClient();
    const { data: conversation, error: conversationError } = await admin
      .from("ai_conversations")
      .select("user_id,title")
      .eq("id", conversationId)
      .maybeSingle();
    if (conversationError) throw new Error("Saved conversation lookup failed");
    if (!conversation) return null;

    const ownerId = conversation.user_id as string;
    if (ownerId !== userId) return { ownerId, title: "", messages: [] };

    const { data: storedMessages, error: messagesError } = await admin
      .from("ai_chat_messages")
      .select("role,content")
      .eq("conversation_id", conversationId)
      .eq("user_id", userId)
      .order("sequence", { ascending: true });
    if (messagesError) throw new Error("Saved messages lookup failed");

    return {
      ownerId,
      title: typeof conversation.title === "string" ? conversation.title : "",
      messages: (storedMessages ?? []).map((row) => ({
        role: row.role === "assistant" ? "assistant" as const : "user" as const,
        content: row.content as string,
      })),
    };
  },
  async persistTurn(userId, conversationId, reservationId, messages, title) {
    const { error } = await serverClient().rpc("ai_chat_persist_turn", {
      p_user_id: userId,
      p_conversation_id: conversationId,
      p_reservation_id: reservationId,
      p_messages: messages,
      p_title: title,
    });
    if (error) throw new Error("Saved conversation write failed");
  },
  async complete(config, messages, maxOutputTokens, maxOutputCharacters, timeoutMs) {
    return await completeForProvider(
      config,
      messages,
      maxOutputTokens,
      maxOutputCharacters,
      timeoutMs,
    );
  },
  async recordUsage(providerId, succeeded) {
    const { error } = await serverClient().rpc("ai_chat_increment_provider_usage", {
      p_provider_id: providerId,
      p_succeeded: succeeded,
    });
    if (error) throw new Error("Usage recording failed");
  },
};

Deno.serve(createAiChatHandler(dependencies));