import { createClient } from "npm:@supabase/supabase-js@2.89.0";
import {
  createAiChatHandler,
  type ChatDependencies,
} from "./handler.ts";
import {
  createDahlCompleter,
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
  async getProviderKey() {
    const { data, error } = await serverClient().rpc("ai_chat_provider_key");
    if (error || typeof data !== "string") return null;
    return data;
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
  async complete(providerKey, messages, maxOutputTokens, maxOutputCharacters, timeoutMs) {
    const model = Deno.env.get("DAHL_CHAT_MODEL") ?? DEFAULT_DAHL_MODEL;
    return await createDahlCompleter(model)(
      providerKey,
      messages,
      maxOutputTokens,
      maxOutputCharacters,
      timeoutMs,
    );
  },
};

Deno.serve(createAiChatHandler(dependencies));