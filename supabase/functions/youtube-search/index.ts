import { serve } from "https://deno.land/std@0.168.0/http/server.ts";

// Provider keys stay in Supabase secrets. The client calls this function with
// its authenticated JWT; no YouTube media is downloaded, hosted or proxied.
// Metadata only is cached server-side to stay inside the Data API quota.
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers":
    "authorization, apikey, content-type, x-client-info",
};

const API = "https://www.googleapis.com/youtube/v3";
const SEARCH_TTL_SECONDS = 30 * 60;
const DETAIL_TTL_SECONDS = 24 * 60 * 60;
const CATEGORY_IDS: Record<string, string> = {
  entertainment: "24",
  music: "10",
  news: "25",
  lifestyle: "22",
  education: "27",
  sports: "17",
  gaming: "20",
};

interface YtThumbnails {
  default?: { url: string };
  medium?: { url: string };
  high?: { url: string };
}

interface YtVideo {
  id: string;
  snippet: {
    title: string;
    description?: string;
    channelTitle: string;
    publishedAt?: string;
    thumbnails?: YtThumbnails;
  };
  contentDetails?: { duration?: string };
  status?: { embeddable?: boolean; privacyStatus?: string };
  statistics?: { viewCount?: string; likeCount?: string };
}

interface DiscoveryResult {
  videos: ReturnType<typeof mapVideo>[];
  nextPageToken: string | null;
  totalResults: number;
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function toInt(value: string | undefined): number {
  const parsed = Number.parseInt(value ?? "0", 10);
  return Number.isFinite(parsed) ? parsed : 0;
}

function parseDuration(iso: string | undefined): number {
  if (!iso) return 0;
  const match = iso.match(
    /^P(?:(\d+)D)?T?(?:(\d+)H)?(?:(\d+)M)?(?:(\d+(?:\.\d+)?)S)?/,
  );
  if (!match) return 0;
  const days = Number.parseInt(match[1] ?? "0", 10);
  const hours = Number.parseInt(match[2] ?? "0", 10);
  const minutes = Number.parseInt(match[3] ?? "0", 10);
  const seconds = Number.parseFloat(match[4] ?? "0");
  return days * 86400 + hours * 3600 + minutes * 60 + Math.round(seconds);
}

function mapVideo(item: YtVideo) {
  const status = item.status ?? {};
  return {
    videoId: item.id,
    title: item.snippet.title,
    creatorName: item.snippet.channelTitle,
    description: item.snippet.description ?? "",
    thumbnailUrl: item.snippet.thumbnails?.high?.url ??
      item.snippet.thumbnails?.medium?.url ??
      item.snippet.thumbnails?.default?.url ?? null,
    publishedAt: item.snippet.publishedAt ?? null,
    duration: parseDuration(item.contentDetails?.duration),
    viewCount: toInt(item.statistics?.viewCount),
    likeCount: toInt(item.statistics?.likeCount),
    embeddable: status.embeddable === true,
    available: status.privacyStatus === "public",
    provider: "youtube",
  };
}

async function youtube(path: string, params: Record<string, string>) {
  const key = Deno.env.get("YOUTUBE_API_KEY");
  if (!key) throw new Error("missing-youtube-key");
  const url = new URL(`${API}/${path}`);
  for (const [name, value] of Object.entries({ ...params, key })) {
    if (value) url.searchParams.set(name, value);
  }
  const response = await fetch(url, { signal: AbortSignal.timeout(8000) });
  if (!response.ok) {
    console.error("youtube provider error", path, response.status);
    throw new Error(`provider-${response.status}`);
  }
  return await response.json();
}

async function cacheKey(parts: Record<string, string>): Promise<string> {
  const raw = Object.entries(parts)
    .sort(([a], [b]) => a.localeCompare(b))
    .map(([name, value]) => `${name}=${value}`)
    .join("&");
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(raw),
  );
  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

function cacheAuth(): { url: string; headers: Record<string, string> } | null {
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !key) return null;
  return {
    url,
    headers: {
      apikey: key,
      Authorization: `Bearer ${key}`,
      "Content-Type": "application/json",
    },
  };
}

async function readCache(key: string): Promise<DiscoveryResult | null> {
  const auth = cacheAuth();
  if (!auth) return null;
  try {
    const response = await fetch(
      `${auth.url}/rest/v1/discover_provider_cache` +
        `?cache_key=eq.${encodeURIComponent(key)}&select=payload,expires_at`,
      { headers: auth.headers, signal: AbortSignal.timeout(5000) },
    );
    if (!response.ok) return null;
    const rows = await response.json();
    const row = Array.isArray(rows) ? rows[0] : null;
    if (!row || new Date(row.expires_at).getTime() <= Date.now()) return null;
    return row.payload as DiscoveryResult;
  } catch (error) {
    console.error(
      "youtube cache read failed",
      error instanceof Error ? error.message : error,
    );
    return null;
  }
}

async function writeCache(
  key: string,
  payload: DiscoveryResult,
  ttlSeconds: number,
): Promise<void> {
  const auth = cacheAuth();
  if (!auth) return;
  try {
    await fetch(`${auth.url}/rest/v1/discover_provider_cache`, {
      method: "POST",
      headers: { ...auth.headers, Prefer: "resolution=merge-duplicates,return=minimal" },
      body: JSON.stringify({
        cache_key: key,
        provider: "youtube",
        payload,
        fetched_at: new Date().toISOString(),
        expires_at: new Date(Date.now() + ttlSeconds * 1000).toISOString(),
      }),
      signal: AbortSignal.timeout(5000),
    });
  } catch (error) {
    console.error(
      "youtube cache write failed",
      error instanceof Error ? error.message : error,
    );
  }
}

async function searchVideos(
  query: string,
  category: string,
  pageToken: string,
  maxResults: number,
  shorts: boolean,
  regionCode: string,
  part: string,
): Promise<DiscoveryResult> {
  const categoryId = CATEGORY_IDS[category];
  const search = await youtube("search", {
    part: "snippet,id",
    type: "video",
    videoEmbeddable: "true",
    videoDuration: "short",
    order: shorts ? "viewCount" : "relevance",
    maxResults: String(maxResults),
    q: query,
    pageToken,
    regionCode,
    ...(categoryId ? { videoCategoryId: categoryId } : {}),
  });
  const ids = (search.items ?? [])
    .filter((item: { id?: { videoId?: string; kind?: string } }) =>
      item.id?.kind === "youtube#video" && Boolean(item.id.videoId)
    )
    .map((item: { id: { videoId: string } }) => item.id.videoId)
    .slice(0, 50);
  if (ids.length === 0) {
    return {
      videos: [],
      nextPageToken: search.nextPageToken ?? null,
      totalResults: 0,
    };
  }
  const detailed = await youtube("videos", { part, id: ids.join(",") });
  const maxDuration = shorts ? 180 : 3600;
  const videos = (detailed.items ?? [])
    .map((item: YtVideo) => mapVideo(item))
    .filter((video: ReturnType<typeof mapVideo>) =>
      video.available &&
      video.embeddable &&
      video.duration > 0 &&
      video.duration <= maxDuration
    );
  return {
    videos,
    nextPageToken: search.nextPageToken ?? null,
    totalResults: toInt(String(search.pageInfo?.totalResults ?? videos.length)),
  };
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { headers: corsHeaders });
  }
  if (req.method !== "POST") return json({ error: "Use POST" }, 405);

  try {
    if (!Deno.env.get("YOUTUBE_API_KEY")) {
      return json({ error: "YouTube key not configured" }, 500);
    }

    const body = await req.json();
    const rawType = String(body?.searchType ?? "search");
    const searchType = ["shorts", "videos", "search"].includes(rawType)
      ? rawType
      : "search";
    const maxResults = Math.min(
      50,
      Math.max(1, Number.parseInt(String(body?.maxResults ?? 8), 10) || 8),
    );
    const part = "snippet,contentDetails,status,statistics";
    const videoId = String(body?.videoId ?? "").trim();
    let query = String(body?.query ?? "").trim();
    const category = String(body?.category ?? "").trim();
    const regionCode = String(body?.regionCode ?? "KE").trim().toUpperCase();

    if (searchType === "videos" && !videoId) {
      return json({ error: "videoId required" }, 400);
    }
    if (searchType !== "videos" && !query) {
      return json({ error: "query required" }, 400);
    }
    if (category === "kenyan") {
      query = [query, "Kenya"].filter(Boolean).join(" ");
    }

    const key = await cacheKey({
      searchType,
      query: searchType === "videos" ? videoId : query.toLowerCase(),
      category,
      pageToken: String(body?.pageToken ?? ""),
      maxResults: String(maxResults),
      regionCode: searchType === "videos" ? "" : regionCode,
    });

    const cached = await readCache(key);
    if (cached) {
      return json({ ...cached, cached: true });
    }

    let result: DiscoveryResult;
    let ttl = SEARCH_TTL_SECONDS;
    if (searchType === "videos") {
      const data = await youtube("videos", { part, id: videoId });
      const videos = (data.items ?? [])
        .map((item: YtVideo) => mapVideo(item))
        .filter((video: ReturnType<typeof mapVideo>) =>
          video.available && video.embeddable
        );
      result = { videos, nextPageToken: null, totalResults: videos.length };
      ttl = DETAIL_TTL_SECONDS;
    } else {
      result = await searchVideos(
        query,
        category,
        String(body?.pageToken ?? ""),
        maxResults,
        searchType === "shorts",
        regionCode,
        part,
      );
    }

    await writeCache(key, result, ttl);
    return json({ ...result, cached: false });
  } catch (error) {
    console.error("youtube-search failed", error instanceof Error ? error.message : error);
    const missingKey = error instanceof Error && error.message === "missing-youtube-key";
    return json(
      { error: missingKey ? "YouTube key not configured" : "YouTube request failed" },
      missingKey ? 500 : 502,
    );
  }
});
