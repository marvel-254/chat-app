import { serve } from "https://deno.land/std@0.168.0/http/server.ts";

// Read-only Audius catalogue proxy. Signed stream URLs are returned as-is:
// Bro never downloads, proxies or caches provider media.
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers":
    "authorization, apikey, content-type, x-client-info",
};

const AUDIUS = "https://api.audius.co/v1";

interface AudiusImage {
  "150x150"?: string;
  "480x480"?: string;
  "640x"?: string;
  "1000x1000"?: string;
}

interface AudiusUser {
  id: string;
  handle?: string;
  name?: string;
  is_verified?: boolean;
  profile_picture?: AudiusImage;
  cover_photo?: AudiusImage;
}

interface AudiusTrack {
  track_id: number | string;
  title: string;
  user?: AudiusUser;
  artwork?: AudiusImage;
  duration?: number;
  permalink_url?: string;
  genre?: string;
  is_explicit?: boolean;
  is_available?: boolean;
  is_streamable?: boolean;
  stream?: { url?: string };
  play_count?: number;
  favorite_count?: number;
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

async function audius(path: string, params: Record<string, string> = {}) {
  const url = new URL(`${AUDIUS}/${path}`);
  for (const [name, value] of Object.entries(params)) {
    if (value) url.searchParams.set(name, value);
  }
  const response = await fetch(url, { signal: AbortSignal.timeout(8000) });
  if (!response.ok) {
    console.error("audius provider error", path, response.status);
    throw new Error(`provider-${response.status}`);
  }
  const payload = await response.json();
  return Array.isArray(payload?.data) ? payload.data : [];
}

function canonical(permalink: string | undefined): string {
  if (!permalink) return "";
  return permalink.startsWith("http") ? permalink : `https://audius.co${permalink}`;
}

function mapTrack(track: AudiusTrack) {
  const available = track.is_available !== false && track.is_streamable !== false;
  const artwork = track.artwork ?? {};
  return {
    id: String(track.track_id),
    title: track.title,
    artist: track.user?.name ?? track.user?.handle ?? "",
    artistName: track.user?.name ?? track.user?.handle ?? "",
    artworkUrl: artwork["480x480"] ?? artwork["150x150"] ?? null,
    duration: track.duration ?? 0,
    canonicalUrl: canonical(track.permalink_url),
    streamUrl: available ? track.stream?.url ?? null : null,
    genre: track.genre ?? null,
    explicit: track.is_explicit === true,
    available,
    plays: track.play_count ?? 0,
    likes: track.favorite_count ?? 0,
    provider: "audius",
  };
}

function mapArtist(user: AudiusUser) {
  return {
    id: user.id,
    username: user.handle ?? "",
    displayName: user.name ?? user.handle ?? "",
    avatarUrl: user.profile_picture?.["150x150"] ?? null,
    coverUrl: user.cover_photo?.["640x"] ?? null,
    verified: user.is_verified === true,
  };
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { headers: corsHeaders });
  }
  if (req.method !== "POST") return json({ error: "Use POST" }, 405);

  try {
    const body = await req.json();
    const action = ["trending", "search", "artist", "track"].includes(body?.action)
      ? body.action
      : "trending";
    const query = String(body?.query ?? "").trim();
    const genre = String(body?.genre ?? "").trim();
    const limit = Math.min(50, Math.max(1, Number.parseInt(String(body?.limit ?? 20), 10) || 20));
    const offset = Math.max(0, Number.parseInt(String(body?.offset ?? 0), 10) || 0);
    const paging = { limit: String(limit), offset: String(offset) };

    if (action === "search") {
      if (!query) return json({ error: "query required" }, 400);
      const data = await audius("tracks/search", { ...paging, query });
      return json({ success: true, results: data.map((item: AudiusTrack) => mapTrack(item)) });
    }

    if (action === "track") {
      if (!query) return json({ error: "track id required" }, 400);
      const [data] = await audius(`tracks/${encodeURIComponent(query)}`);
      if (!data) return json({ error: "Track not found" }, 404);
      return json({ success: true, track: mapTrack(data as AudiusTrack) });
    }

    if (action === "artist") {
      if (!query) return json({ error: "artist id required" }, 400);
      const [user] = await audius(`users/${encodeURIComponent(query)}`);
      if (!user) return json({ error: "Artist not found" }, 404);
      const tracks = await audius(`users/${encodeURIComponent(query)}/tracks`, paging);
      return json({
        success: true,
        artist: mapArtist(user as AudiusUser),
        artistTracks: tracks.map((item: AudiusTrack) => mapTrack(item)),
      });
    }

    const trendingParams = genre ? { ...paging, genre } : paging;
    const data = await audius("tracks/trending", trendingParams);
    const tracks = data.map((item: AudiusTrack) => mapTrack(item));
    const artists = data
      .map((item: AudiusTrack) => item.user)
      .filter((user: AudiusUser | undefined): user is AudiusUser => Boolean(user?.id));
    const uniqueArtists = Array.from(
      new Map(artists.map((user: AudiusUser) => [user.id, mapArtist(user)])).values(),
    );
    return json({ success: true, results: tracks, artists: uniqueArtists });
  } catch (error) {
    console.error("audius-search failed", error instanceof Error ? error.message : error);
    return json({ error: "Audius request failed" }, 502);
  }
});
