import { serve } from "https://deno.land/std@0.168.0/http/server.ts";

// Provider keys stay in Supabase secrets. The client calls this function with
// its authenticated JWT; no YouTube media is downloaded, hosted or proxied.
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers":
    "authorization, apikey, content-type, x-client-info",
};

const API = "https://www.googleapis.com/youtube/v3";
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
  contentDetails?: {
    duration?: string;
    regionRestriction?: { allowed?: string[]; blocked?: string[] };
  };
  status?: { embeddable?: boolean; privacyStatus?: string };
  statistics?: { viewCount?: string; likeCount?: string };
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

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { headers: corsHeaders });
  }
  if (req.method !== "POST") return json({ error: "Use POST" }, 405);

  try {
    const apiKey = Deno.env.get("YOUTUBE_API_KEY");
    if (!apiKey) return json({ error: "YouTube key not configured" }, 500);

    const body = await req.json();
    const searchType = body?.searchType === "videos" ? "videos" : "search";
    const maxResults = Math.min(
      50,
      Math.max(1, Number.parseInt(String(body?.maxResults ?? 8), 10) || 8),
    );
    const part = "snippet,contentDetails,status,statistics";

    if (searchType === "videos") {
      const videoId = String(body?.videoId ?? "").trim();
      if (!videoId) return json({ error: "videoId required" }, 400);
      const data = await youtube("videos", { part, id: videoId });
      const videos = (data.items ?? [])
        .map((item: YtVideo) => mapVideo(item))
        .filter((video: ReturnType<typeof mapVideo>) =>
          video.available && video.embeddable
        );
      return json({ videos, totalResults: videos.length, nextPageToken: null });
    }

    let query = String(body?.query ?? "").trim();
    const category = String(body?.category ?? "").trim();
    const categoryId = CATEGORY_IDS[category];
    if (category === "kenyan") query = [query, "Kenya"].filter(Boolean).join(" ");
    if (!query) return json({ error: "query required" }, 400);

    // search.list only returns snippet + id. Duration, privacy and embeddable
    // come from the videos.list enrichment below.
    const search = await youtube("search", {
      part: "snippet,id",
      type: "video",
      videoEmbeddable: "true",
      videoDuration: "short",
      maxResults: String(maxResults),
      q: query,
      pageToken: String(body?.pageToken ?? ""),
      ...(categoryId ? { videoCategoryId: categoryId } : {}),
    });
    const ids = (search.items ?? [])
      .filter((item: { id?: { videoId?: string; kind?: string } }) =>
        item.id?.kind === "youtube#video" && Boolean(item.id.videoId)
      )
      .map((item: { id: { videoId: string } }) => item.id.videoId)
      .slice(0, 50);
    if (ids.length === 0) {
      return json({ videos: [], nextPageToken: search.nextPageToken ?? null, totalResults: 0 });
    }

    const detailed = await youtube("videos", { part, id: ids.join(",") });
    const videos = (detailed.items ?? [])
      .map((item: YtVideo) => mapVideo(item))
      .filter((video: ReturnType<typeof mapVideo>) =>
        video.available &&
        video.embeddable &&
        video.duration > 0 &&
        video.duration <= 3600
      );
    return json({
      videos,
      nextPageToken: search.nextPageToken ?? null,
      totalResults: toInt(String(search.pageInfo?.totalResults ?? videos.length)),
    });
  } catch (error) {
    console.error("youtube-search failed", error instanceof Error ? error.message : error);
    const missingKey = error instanceof Error && error.message === "missing-youtube-key";
    return json(
      { error: missingKey ? "YouTube key not configured" : "YouTube request failed" },
      missingKey ? 500 : 502,
    );
  }
});
