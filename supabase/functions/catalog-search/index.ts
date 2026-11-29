import { serve } from "https://deno.land/std@0.168.0/http/server.ts";

// Read-only catalogue proxy for keyless public music APIs. Deezer previews and
// Apple Music previews are 30-second clips; Bro never proxies or caches media.
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers":
    "authorization, apikey, content-type, x-client-info",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

async function fetchJson(url: URL): Promise<any> {
  const response = await fetch(url, {
    headers: { Accept: "application/json" },
    signal: AbortSignal.timeout(15000),
  });
  if (!response.ok) {
    console.error("catalog provider error", url.hostname, response.status);
    throw new Error(`provider-${response.status}`);
  }
  return await response.json();
}

function mapDeezer(track: any) {
  const artwork = track?.album ?? {};
  return {
    id: String(track?.id ?? ""),
    title: String(track?.title ?? ""),
    artist: String(track?.artist?.name ?? ""),
    artistName: String(track?.artist?.name ?? ""),
    artworkUrl: artwork.cover_medium ?? artwork.cover ?? null,
    duration: Number(track?.duration ?? 0),
    canonicalUrl: String(track?.link ?? ""),
    streamUrl: track?.preview ?? null,
    genre: artwork?.genre?.name ?? null,
    explicit: track?.explicit_lyrics === true,
    available: true,
    plays: 0,
    likes: 0,
    provider: "deezer",
    previewOnly: true,
  };
}

function mapItunes(track: any) {
  return {
    id: String(track?.trackId ?? ""),
    title: String(track?.trackName ?? ""),
    artist: String(track?.artistName ?? ""),
    artistName: String(track?.artistName ?? ""),
    artworkUrl: track?.artworkUrl100 ?? null,
    duration: Math.round(Number(track?.trackTimeMillis ?? 0) / 1000),
    canonicalUrl: String(track?.trackViewUrl ?? ""),
    streamUrl: track?.previewUrl ?? null,
    genre: track?.primaryGenreName ?? null,
    explicit: track?.trackExplicitness !== "notExplicit",
    available: true,
    plays: 0,
    likes: 0,
    provider: "itunes",
    previewOnly: true,
  };
}

function asArray(value: unknown): any[] {
  return Array.isArray(value) ? value : [];
}

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Use POST" }, 405);

  try {
    const body = await req.json();
    const provider = body?.provider === "itunes" ? "itunes"
      : body?.provider === "deezer" ? "deezer"
      : "";
    if (!provider) return json({ error: "Unknown provider" }, 400);

    const action = ["search", "trending", "track"].includes(body?.action)
      ? body.action
      : "search";
    const query = String(body?.query ?? "").trim();
    const genre = String(body?.genre ?? "").trim();
    const offset = Math.max(0, Number.parseInt(String(body?.offset ?? 0), 10) || 0);
    const limit = Math.min(50, Math.max(1, Number.parseInt(String(body?.limit ?? 20), 10) || 20));

    if (action === "track") {
      if (!query) return json({ error: "track id required" }, 400);
      if (provider === "deezer") {
        const payload = await fetchJson(
          new URL(`https://api.deezer.com/track/${encodeURIComponent(query)}`),
        );
        if (payload?.error) return json({ error: "Track not found" }, 404);
        return json({ success: true, results: [mapDeezer(payload)] });
      }
      const url = new URL("https://itunes.apple.com/lookup");
      url.searchParams.set("id", query);
      url.searchParams.set("entity", "song");
      url.searchParams.set("country", "KE");
      const payload = await fetchJson(url);
      const songs = asArray(payload?.results)
        .filter((item) => item?.wrapperType === "track" && item?.kind === "song")
        .slice(0, 1)
        .map(mapItunes);
      if (songs.length === 0) return json({ error: "Track not found" }, 404);
      return json({ success: true, results: songs });
    }

    if (provider === "deezer") {
      const url = action === "trending"
        ? new URL("https://api.deezer.com/chart/0/tracks")
        : new URL("https://api.deezer.com/search");
      if (action === "trending") {
        url.searchParams.set("limit", String(limit));
        url.searchParams.set("index", String(offset));
      } else {
        if (!query) return json({ error: "query required" }, 400);
        url.searchParams.set("q", query);
        url.searchParams.set("limit", String(limit));
        url.searchParams.set("index", String(offset));
      }
      const payload = await fetchJson(url);
      return json({
        success: true,
        results: asArray(payload?.data).map(mapDeezer),
        artists: [],
      });
    }

    // iTunes has no chart or offset parameter. Trending uses the East Africa
    // storefront search with a curated term; paging is emulated by overfetching.
    const term = action === "trending"
      ? (query || genre || "top hits")
      : query;
    if (!term) return json({ error: "query required" }, 400);
    const url = new URL("https://itunes.apple.com/search");
    url.searchParams.set("term", term);
    url.searchParams.set("entity", "song");
    url.searchParams.set("country", "KE");
    url.searchParams.set("limit", String(Math.min(200, limit + offset)));
    const payload = await fetchJson(url);
    const songs = asArray(payload?.results)
      .filter((item) => item?.wrapperType === "track" && item?.kind === "song")
      .slice(offset, offset + limit)
      .map(mapItunes);
    return json({ success: true, results: songs, artists: [] });
  } catch (error) {
    console.error(
      "catalog-search failed",
      error instanceof Error ? error.message : error,
    );
    return json({ error: "Catalog request failed" }, 502);
  }
});
