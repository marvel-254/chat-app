// supabase/functions/music-stream-proxy/index.ts
// Proxies audio streams from music providers to bypass CORS and signed-URL issues.
// Supports range requests for seeking and proper caching headers.

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, range",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Expose-Headers": "Content-Length, Content-Range, Accept-Ranges, Cache-Control",
};

function extractStreamUrl(payload: any): string | null {
  if (!payload || typeof payload !== "object") return null;

  // Direct top-level streamUrl / stream_url (legacy shape).
  if (typeof payload.streamUrl === "string" && payload.streamUrl) return payload.streamUrl;
  if (typeof payload.stream_url === "string" && payload.stream_url) return payload.stream_url;

  // audius-search track shape: { success, track: { streamUrl } }
  if (payload.track && typeof payload.track === "object") {
    const t = payload.track;
    if (typeof t.streamUrl === "string" && t.streamUrl) return t.streamUrl;
    if (typeof t.stream_url === "string" && t.stream_url) return t.stream_url;
  }

  // catalog-search / audius-search list shape: { success, results: [ { streamUrl } ] }
  if (Array.isArray(payload.results)) {
    for (const item of payload.results) {
      if (!item || typeof item !== "object") continue;
      if (typeof item.streamUrl === "string" && item.streamUrl) return item.streamUrl;
      if (typeof item.stream_url === "string" && item.stream_url) return item.stream_url;
      if (typeof item.previewUrl === "string" && item.previewUrl) return item.previewUrl;
      if (typeof item.preview === "string" && item.preview) return item.preview;
    }
  }

  // Deezer/Apple raw preview shapes
  if (typeof payload.previewUrl === "string" && payload.previewUrl) return payload.previewUrl;
  if (typeof payload.preview === "string" && payload.preview) return payload.preview;

  return null;
}

serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const supabaseClient = createClient(
      Deno.env.get("SUPABASE_URL") ?? "",
      Deno.env.get("SUPABASE_ANON_KEY") ?? "",
      { global: { headers: { Authorization: `Bearer ${Deno.env.get("SUPABASE_ANON_KEY") ?? ""}` } } }
    );

    // Verify user is authenticated
    const { data: { user }, error: authError } = await supabaseClient.auth.getUser();
    if (authError || !user) {
      return new Response(JSON.stringify({ error: "Unauthorized" }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    let streamUrl: string | null = null;
    let provider: string | null = null;
    let trackId: string | null = null;

    // Handle GET requests with query params (for direct audio streaming)
    if (req.method === "GET") {
      const url = new URL(req.url);
      streamUrl = url.searchParams.get("url");
      provider = url.searchParams.get("provider");
      trackId = url.searchParams.get("trackId");
    }

    // Handle POST requests (original API)
    if (req.method === "POST") {
      const body = await req.json();
      trackId = body.trackId;
      provider = body.provider;

      if (!trackId || !provider) {
        return new Response(JSON.stringify({ error: "trackId and provider required" }), {
          status: 400,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
      }

      // Validate provider
      const allowedProviders = ["audius", "deezer", "itunes"];
      if (!allowedProviders.includes(provider)) {
        return new Response(JSON.stringify({ error: "Invalid provider" }), {
          status: 400,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
      }

      // Call the provider-specific function to get the track and stream URL.
      const functionName = provider === "audius" ? "audius-search" : "catalog-search";
      const { data: trackData, error: trackError } = await supabaseClient.functions.invoke(functionName, {
        body: { action: "track", query: trackId, provider },
      });

      if (trackError || !trackData) {
        return new Response(JSON.stringify({ error: "Track not found" }), {
          status: 404,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
      }

      streamUrl = extractStreamUrl(trackData);
    }

    if (!streamUrl) {
      return new Response(JSON.stringify({ error: "No stream URL available" }), {
        status: 404,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    // If this is a GET request with a URL, proxy the audio stream
    if (req.method === "GET" && streamUrl) {
      return await proxyAudioStream(req, streamUrl);
    }

    // For POST, return the proxied URL that the client will use for streaming
    // The client will call GET /functions/v1/music-stream-proxy?url=...&provider=...
    const proxyBaseUrl = `${Deno.env.get("SUPABASE_URL")}/functions/v1/music-stream-proxy`;
    const proxiedUrl = `${proxyBaseUrl}?url=${encodeURIComponent(streamUrl)}&provider=${provider}&trackId=${trackId}`;

    return new Response(
      JSON.stringify({
        streamUrl: proxiedUrl,
        expiresIn: 300, // 5 minutes
        trackId,
        provider,
      }),
      {
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      }
    );
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    return new Response(JSON.stringify({ error: message }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});

async function proxyAudioStream(req: Request, streamUrl: string): Promise<Response> {
  try {
    // Validate URL
    const uri = new URL(streamUrl);
    if (uri.protocol !== "https:" && uri.protocol !== "http:") {
      return new Response(JSON.stringify({ error: "Invalid stream URL" }), {
        status: 400,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    // Handle range requests for seeking
    const rangeHeader = req.headers.get("Range");
    const fetchHeaders: Record<string, string> = {
      "User-Agent": "Mozilla/5.0 (compatible; BRO Music Proxy)",
      Accept: "audio/*, */*",
    };

    if (rangeHeader) {
      fetchHeaders["Range"] = rangeHeader;
    }

    // Fetch from upstream provider
    const upstreamResponse = await fetch(uri.toString(), {
      headers: fetchHeaders,
      signal: AbortSignal.timeout(30000),
    });

    if (!upstreamResponse.ok && upstreamResponse.status !== 206) {
      console.error("Upstream stream error", upstreamResponse.status, streamUrl);
      return new Response(JSON.stringify({ error: "Stream unavailable" }), {
        status: upstreamResponse.status,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    // Build response headers
    const responseHeaders = new Headers(corsHeaders);
    responseHeaders.set("Accept-Ranges", "bytes");
    responseHeaders.set("Cache-Control", "public, max-age=300"); // 5 min cache

    // Copy relevant headers from upstream
    const contentType = upstreamResponse.headers.get("Content-Type");
    if (contentType) responseHeaders.set("Content-Type", contentType);

    const contentLength = upstreamResponse.headers.get("Content-Length");
    if (contentLength) responseHeaders.set("Content-Length", contentLength);

    const contentRange = upstreamResponse.headers.get("Content-Range");
    if (contentRange) responseHeaders.set("Content-Range", contentRange);

    const lastModified = upstreamResponse.headers.get("Last-Modified");
    if (lastModified) responseHeaders.set("Last-Modified", lastModified);

    const etag = upstreamResponse.headers.get("ETag");
    if (etag) responseHeaders.set("ETag", etag);

    // Return proxied stream
    return new Response(upstreamResponse.body, {
      status: upstreamResponse.status,
      headers: responseHeaders,
    });
  } catch (error) {
    console.error("Proxy stream error", error);
    return new Response(JSON.stringify({ error: "Proxy failed" }), {
      status: 502,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
}