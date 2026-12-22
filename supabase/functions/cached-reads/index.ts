import {
  CACHE_TTL,
  CacheError,
  createCache,
  createUpstashClient,
  makePolicy,
  sanitizeToken,
  cacheKey,
  clampTtl,
  backoffDelay,
  createMetrics,
  snapshot,
  namespacePolicy,
  type CacheFacade,
  type UpstashClient,
} from "./cache_core.ts";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Authorization, Content-Type, X-Cache-Bypass",
  "Access-Control-Max-Age": "86400",
};

// Supabase PostgREST fallback
async function fetchFromSupabase(
  supabaseUrl: string,
  serviceKey: string,
  table: string,
  queryParams: Record<string, string>,
  authorization?: string,
): Promise<string | null> {
  const url = new URL(`${supabaseUrl}/rest/v1/${table}`);
  for (const [k, v] of Object.entries(queryParams)) {
    url.searchParams.set(k, v);
  }
  const headers: Record<string, string> = {
    apikey: serviceKey,
    Accept: "application/json",
  };
  if (authorization) headers.Authorization = authorization;

  const res = await fetch(url, { headers, signal: AbortSignal.timeout(5000) });
  if (!res.ok) return null;
  const data = await res.json();
  return JSON.stringify(data);
}

// Main handler
Deno.serve(async (req: Request): Promise<Response> => {
  const url = new URL(req.url);

  // CORS preflight
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: CORS });
  }

  // Only GET and POST
  if (req.method !== "GET" && req.method !== "POST") {
    return Response.json({ error: "Method not allowed" }, { status: 405, headers: CORS });
  }

  // Bypass cache header for testing/debugging
  const bypassCache = req.headers.get("X-Cache-Bypass") === "true";

  const cache = cacheFromEnv(Deno.env.toObject());
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");

  if (!supabaseUrl || !serviceKey || !anonKey) {
    return Response.json({ error: "Supabase not configured" }, { status: 503, headers: CORS });
  }

  // Health check
  if (req.method === "GET" && url.pathname === "/health") {
    return Response.json({
      status: cache ? "ok" : "cache_disabled",
      timestamp: new Date().toISOString(),
      cache_metrics: cache ? snapshot(cache.metrics) : null,
    }, { headers: CORS });
  }

  // Metrics endpoint
  if (req.method === "GET" && url.pathname === "/metrics") {
    return Response.json({
      cache_enabled: !!cache,
      metrics: cache ? snapshot(cache.metrics) : null,
    }, { headers: CORS });
  }

  // POST-based action routing (for Dart client compatibility)
  if (req.method === "POST") {
    let body: Record<string, unknown> = {};
    try {
      body = await req.json();
    } catch { }

    const action = body.action as string | undefined;

    // Health / metrics (POST variant; GET /health and /metrics also exist)
    if (action === "health" || action === "metrics") {
      return Response.json(
        {
          status: cache ? "ok" : "cache_disabled",
          cache_enabled: !!cache,
          timestamp: new Date().toISOString(),
          metrics: cache ? snapshot(cache.metrics) : null,
        },
        { headers: CORS },
      );
    }

    // Invalidation
    if (action === "invalidate") {
      const namespace = body.namespace as string | undefined;
      const token = body.token as string | undefined;
      if (!namespace || !token) {
        return Response.json({ error: "namespace and token required" }, { status: 400, headers: CORS });
      }
      if (!cache) {
        return Response.json({ ok: false, reason: "cache_disabled" }, { headers: CORS });
      }
      const ok = await cache.delete(namespace, token);
      return Response.json({ ok, namespace, token }, { headers: CORS });
    }

    // Profile read
    if (action === "getProfile") {
      const userId = body.userId as string | undefined;
      if (!userId) return Response.json({ error: "userId required" }, { status: 400, headers: CORS });
      const token = `u:${userId}`;

      const upstream = async () => {
        const data = await fetchFromSupabase(
          supabaseUrl,
          serviceKey,
          "profiles",
          { select: "id,username,display_name,avatar_url,privacy_flags", id: `eq.${userId}` },
        );
        if (!data) return null;
        const rows = JSON.parse(data);
        return Array.isArray(rows) && rows.length ? JSON.stringify(rows[0]) : null;
      };

      let value: string | null = null;
      if (!bypassCache && cache) {
        value = await cache.get("profiles", token, upstream);
      } else {
        value = await upstream();
      }

      if (!value) {
        return Response.json({ error: "Profile not found" }, { status: 404, headers: CORS });
      }
      return Response.json(JSON.parse(value), { headers: CORS });
    }

    // Group read
    if (action === "getGroup") {
      const groupId = body.groupId as string | undefined;
      if (!groupId) return Response.json({ error: "groupId required" }, { status: 400, headers: CORS });
      const token = `g:${groupId}`;

      const upstream = async () => {
        const data = await fetchFromSupabase(
          supabaseUrl,
          serviceKey,
          "groups",
          { select: "id,name,description,avatar_url,privacy,member_count", id: `eq.${groupId}` },
        );
        if (!data) return null;
        const rows = JSON.parse(data);
        return Array.isArray(rows) && rows.length ? JSON.stringify(rows[0]) : null;
      };

      let value: string | null = null;
      if (!bypassCache && cache) {
        value = await cache.get("groups", token, upstream);
      } else {
        value = await upstream();
      }

      if (!value) {
        return Response.json({ error: "Group not found" }, { status: 404, headers: CORS });
      }
      return Response.json(JSON.parse(value), { headers: CORS });
    }

    // Feed read
    if (action === "getFeed") {
      const cursor = (body.cursor as string) ?? "0";
      const limit = Math.min(Number(body.limit) ?? 20, 50);
      const token = `feed:${cursor}:${limit}`;

      const upstream = async () => {
        const params: Record<string, string> = {
          select: "id,author_id,content,media,created_at,reply_count,reaction_counts",
          order: "created_at.desc",
          limit: String(limit),
        };
        if (cursor !== "0") {
          params.created_at = `lt.${cursor}`;
        }
        return fetchFromSupabase(
          supabaseUrl,
          serviceKey,
          "posts",
          params,
        );
      };

      let value: string | null = null;
      if (!bypassCache && cache) {
        value = await cache.get("feed", token, upstream);
      } else {
        value = await upstream();
      }

      if (!value) {
        return Response.json({ posts: [], next_cursor: null }, { headers: CORS });
      }
      const parsed = JSON.parse(value);
      const nextCursor = Array.isArray(parsed) && parsed.length > 0
        ? parsed[parsed.length - 1].created_at
        : null;
      return Response.json({ posts: parsed, next_cursor: nextCursor }, { headers: CORS });
    }

    return Response.json({ error: `Unknown action: ${action}` }, { status: 400, headers: CORS });
  }

  // GET-based RESTful endpoints (for direct HTTP clients)
  if (req.method === "GET") {
    // Profile metadata
    const profileMatch = url.pathname.match(/^\/profiles\/([^/]+)$/);
    if (profileMatch) {
      const userId = profileMatch[1];
      const token = `u:${userId}`;

      const upstream = async () => {
        const data = await fetchFromSupabase(
          supabaseUrl,
          serviceKey,
          "profiles",
          { select: "id,username,display_name,avatar_url,privacy_flags", id: `eq.${userId}` },
        );
        if (!data) return null;
        const rows = JSON.parse(data);
        return Array.isArray(rows) && rows.length ? JSON.stringify(rows[0]) : null;
      };

      let value: string | null = null;
      if (!bypassCache && cache) {
        value = await cache.get("profiles", token, upstream);
      } else {
        value = await upstream();
      }

      if (!value) {
        return Response.json({ error: "Profile not found" }, { status: 404, headers: CORS });
      }
      return Response.json(JSON.parse(value), { headers: CORS });
    }

    // Group metadata
    const groupMatch = url.pathname.match(/^\/groups\/([^/]+)$/);
    if (groupMatch) {
      const groupId = groupMatch[1];
      const token = `g:${groupId}`;

      const upstream = async () => {
        const data = await fetchFromSupabase(
          supabaseUrl,
          serviceKey,
          "groups",
          { select: "id,name,description,avatar_url,privacy,member_count", id: `eq.${groupId}` },
        );
        if (!data) return null;
        const rows = JSON.parse(data);
        return Array.isArray(rows) && rows.length ? JSON.stringify(rows[0]) : null;
      };

      let value: string | null = null;
      if (!bypassCache && cache) {
        value = await cache.get("groups", token, upstream);
      } else {
        value = await upstream();
      }

      if (!value) {
        return Response.json({ error: "Group not found" }, { status: 404, headers: CORS });
      }
      return Response.json(JSON.parse(value), { headers: CORS });
    }

    // Feed page
    const feedMatch = url.pathname.match(/^\/feed$/);
    if (feedMatch) {
      const cursor = url.searchParams.get("cursor") ?? "0";
      const limit = Math.min(Number(url.searchParams.get("limit")) ?? 20, 50);
      const token = `feed:${cursor}:${limit}`;

      const upstream = async () => {
        const params: Record<string, string> = {
          select: "id,author_id,content,media,created_at,reply_count,reaction_counts",
          order: "created_at.desc",
          limit: String(limit),
        };
        if (cursor !== "0") {
          params.created_at = `lt.${cursor}`;
        }
        return fetchFromSupabase(
          supabaseUrl,
          serviceKey,
          "posts",
          params,
        );
      };

      let value: string | null = null;
      if (!bypassCache && cache) {
        value = await cache.get("feed", token, upstream);
      } else {
        value = await upstream();
      }

      if (!value) {
        return Response.json({ posts: [], next_cursor: null }, { headers: CORS });
      }
      const parsed = JSON.parse(value);
      const nextCursor = Array.isArray(parsed) && parsed.length > 0
        ? parsed[parsed.length - 1].created_at
        : null;
      return Response.json({ posts: parsed, next_cursor: nextCursor }, { headers: CORS });
    }

    return Response.json({ error: "Not found" }, { status: 404, headers: CORS });
  }

  return Response.json({ error: "Not found" }, { status: 404, headers: CORS });
});