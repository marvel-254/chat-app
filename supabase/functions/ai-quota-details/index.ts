import { createClient } from "npm:@supabase/supabase-js@2.89.0";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
  "Cache-Control": "no-store",
};

function json(status: number, body: unknown) {
  return Response.json(body, { status, headers: corsHeaders });
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders });
  }
  if (request.method !== "GET") {
    return json(405, { error: "Method not allowed." });
  }

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return json(401, { error: "Sign in to view Bestie details." });
  }
  const token = authorization.slice(7).trim();
  if (!token) return json(401, { error: "Sign in to view Bestie details." });

  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anonKey || !serviceRoleKey) {
    return json(503, { error: "Bestie is temporarily unavailable." });
  }

  const callerClient = createClient(url, anonKey, {
    global: { headers: { Authorization: 'Bearer ' + token } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: userData, error: userError } =
    await callerClient.auth.getUser(token);
  if (userError || !userData.user) {
    return json(401, { error: "Your session is invalid. Sign in again." });
  }
  const userId = userData.user.id;

  const admin = createClient(url, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: limits, error } = await admin.rpc("ai_chat_current_limits", {
    p_user_id: userId,
    p_conversation_id: crypto.randomUUID(),
    p_now: new Date().toISOString(),
  });
  if (error || !limits) {
    return json(503, { error: "Chat usage limits are temporarily unavailable." });
  }

  return json(200, {
    quota: {
      rateRemaining: limits.rateRemaining,
      conversationRemaining: limits.conversationRemaining,
      dailyRemaining: limits.dailyRemaining,
      rateResetAt: limits.rateResetAt,
      dailyResetAt: limits.dailyResetAt,
    },
    fetchedAt: new Date().toISOString(),
    refreshAvailable: true,
  });
});
