import { createClient } from "npm:@supabase/supabase-js@2.89.0";

interface HealthResponse {
  status: "ok" | "degraded" | "down";
  timestamp: string;
  version: string;
  checks: {
    database: { status: "ok" | "error"; latency_ms?: number; error?: string };
    auth: { status: "ok" | "error"; latency_ms?: number; error?: string };
    realtime: { status: "ok" | "error"; latency_ms?: number; error?: string };
  };
}

async function checkDatabase(supabaseUrl: string, serviceKey: string): Promise<HealthResponse["checks"]["database"]> {
  const start = Date.now();
  try {
    const client = createClient(supabaseUrl, serviceKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    // Simple query to verify database connectivity
    const { error } = await client.from("profiles").select("id").limit(1);
    if (error) throw error;
    return { status: "ok", latency_ms: Date.now() - start };
  } catch (error) {
    return { status: "error", latency_ms: Date.now() - start, error: String(error) };
  }
}

async function checkAuth(supabaseUrl: string, anonKey: string): Promise<HealthResponse["checks"]["auth"]> {
  const start = Date.now();
  try {
    const client = createClient(supabaseUrl, anonKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    // Verify auth endpoint is reachable
    const { data, error } = await client.auth.getSession();
    // getSession may return null session for anon, but should not error on connectivity
    if (error && error.message !== "Auth session missing!") throw error;
    return { status: "ok", latency_ms: Date.now() - start };
  } catch (error) {
    return { status: "error", latency_ms: Date.now() - start, error: String(error) };
  }
}

async function checkRealtime(supabaseUrl: string, anonKey: string): Promise<HealthResponse["checks"]["realtime"]> {
  const start = Date.now();
  try {
    const client = createClient(supabaseUrl, anonKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    // Check if realtime is accessible by creating a test channel
    // We don't actually subscribe, just verify the endpoint is reachable
    const channel = client.channel("health-check", { config: { broadcast: { self: false } } });
    await new Promise<void>((resolve, reject) => {
      const timeout = setTimeout(() => reject(new Error("Realtime timeout")), 3000);
      channel.subscribe((status) => {
        if (status === "SUBSCRIBED") {
          clearTimeout(timeout);
          channel.unsubscribe();
          resolve();
        } else if (status === "CHANNEL_ERROR" || status === "TIMED_OUT") {
          clearTimeout(timeout);
          reject(new Error(`Realtime status: ${status}`));
        }
      });
    });
    return { status: "ok", latency_ms: Date.now() - start };
  } catch (error) {
    return { status: "error", latency_ms: Date.now() - start, error: String(error) };
  }
}

Deno.serve(async (req: Request): Promise<Response> => {
  // Handle CORS preflight
  if (req.method === "OPTIONS") {
    return new Response(null, {
      status: 200,
      headers: {
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Methods": "GET, OPTIONS",
        "Access-Control-Allow-Headers": "Content-Type, Authorization",
        "Access-Control-Max-Age": "86400",
      },
    });
  }

  // Only allow GET
  if (req.method !== "GET") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), {
      status: 405,
      headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
    });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const version = Deno.env.get("APP_VERSION") || "unknown";

  if (!supabaseUrl || !anonKey || !serviceKey) {
    return new Response(JSON.stringify({
      status: "down",
      timestamp: new Date().toISOString(),
      version,
      checks: {
        database: { status: "error", error: "Supabase not configured" },
        auth: { status: "error", error: "Supabase not configured" },
        realtime: { status: "error", error: "Supabase not configured" },
      },
    } satisfies HealthResponse), {
      status: 503,
      headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
    });
  }

  // Run all checks in parallel
  const [database, auth, realtime] = await Promise.all([
    checkDatabase(supabaseUrl, serviceKey),
    checkAuth(supabaseUrl, anonKey),
    checkRealtime(supabaseUrl, anonKey),
  ]);

  const checks = { database, auth, realtime };
  const hasErrors = Object.values(checks).some(c => c.status === "error");
  const overallStatus: HealthResponse["status"] = hasErrors ? "degraded" : "ok";

  const response: HealthResponse = {
    status: overallStatus,
    timestamp: new Date().toISOString(),
    version,
    checks,
  };

  return new Response(JSON.stringify(response), {
    status: overallStatus === "ok" ? 200 : 503,
    headers: {
      "Content-Type": "application/json",
      "Access-Control-Allow-Origin": "*",
      "Cache-Control": "no-cache, no-store, must-revalidate",
    },
  });
});