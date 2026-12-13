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
  if (!url || !anonKey) {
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

  return json(200, {
    disclosure: {
      providerName: "Dahl Inference",
      providerPrivacyUrl:
        "https://inference.dahl.global/privacy",
      retentionDescription:
        "Conversation messages are stored in your BRO account for the history you keep. Unsaved chats are not persisted.",
      retentionUrl: "https://github.com/marvel-254/chat-app/blob/main/PRIVACY.md",
      dataProcessingDescription:
        "Your messages are sent to the inference provider to generate a reply. Bestie cannot access your BRO account or take actions.",
    },
  });
});
