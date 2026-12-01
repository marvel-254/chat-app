import { createClient } from "npm:@supabase/supabase-js@2.89.0";
import {
  createAiAdminHandler,
  type AiAdminDependencies,
} from "./handler.ts";

function callerClient(token: string) {
  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!url || !anonKey) throw new Error("Supabase is not configured");
  return createClient(url, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

const dependencies: AiAdminDependencies = {
  async authenticate(token) {
    const { data, error } = await callerClient(token).auth.getUser(token);
    if (error || !data.user) return null;
    return { id: data.user.id };
  },
  async authorize(token, _userId, requireAal2) {
    const { data, error } = await callerClient(token).rpc("is_ai_operator", {
      p_require_aal2: requireAal2,
    });
    if (error) throw new Error("Operator authorization is unavailable");
    return data === true;
  },
  async getStatus(token) {
    const { data, error } = await callerClient(token).rpc("ai_admin_status");
    if (error) throw new Error("System status is unavailable");
    return data;
  },
  async rotateKey(token, _userId, providerKey) {
    const { data, error } = await callerClient(token).rpc(
      "ai_admin_rotate_key",
      { p_new_key: providerKey },
    );
    if (error) throw new Error("Key rotation failed");
    return data;
  },
};

Deno.serve(createAiAdminHandler(dependencies));