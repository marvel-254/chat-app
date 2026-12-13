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

const STARTERS = [
  {
    id: "explain-simple",
    label: "Explain simply",
    prompt: "Explain the concept of [topic] in simple terms I can understand.",
    category: "learning",
  },
  {
    id: "brainstorm",
    label: "Brainstorm ideas",
    prompt: "Help me brainstorm five creative ideas for [goal].",
    category: "creative",
  },
  {
    id: "summarize",
    label: "Summarize",
    prompt: "Summarize the key points of the following text: [text]",
    category: "writing",
  },
  {
    id: "plan",
    label: "Make a plan",
    prompt: "Help me plan a step-by-step approach to [task].",
    category: "planning",
  },
  {
    id: "rewrite",
    label: "Rewrite clearly",
    prompt: "Rewrite the following so it is clear and concise: [text]",
    category: "writing",
  },
];

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders });
  }
  if (request.method !== "GET") {
    return json(405, { error: "Method not allowed." });
  }

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return json(401, { error: "Sign in to use Bestie." });
  }
  const token = authorization.slice(7).trim();
  if (!token) return json(401, { error: "Sign in to use Bestie." });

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

  return json(200, { prompts: STARTERS });
});
