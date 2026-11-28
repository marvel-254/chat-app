import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "npm:@supabase/supabase-js@2.89.0";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
};

interface YouTubeSearchResponse {
  kind: string;
  etag: string;
  nextPageToken: string | null;
  items: YouTubeVideoItem[];
}

interface YouTubeVideoItem {
  kind: string;
  etag: string;
  id: YouTubeVideoId;
  snippet: YouTubeVideoSnippet;
  contentDetails: YouTubeVideoContentDetails;
  statistics?: YouTubeVideoStatistics;
  status?: YouTubeVideoStatus;
}

interface YouTubeVideoId {
  kind: string;
  videoId: string;
}

interface YouTubeVideoSnippet {
  publishedAt: string;
  channelId: string;
  title: string;
  description: string;
  thumbnails: YouTubeVideoThumbnails;
  channelTitle: string;
  tags?: string[];
  categoryId: string;
}

interface YouTubeVideoThumbnails {
  default: YouTubeVideoThumbnail;
  medium: YouTubeVideoThumbnail;
  high: YouTubeVideoThumbnail;
  standard?: YouTubeVideoThumbnail;
  maxres?: YouTubeVideoThumbnail;
}

interface YouTubeVideoThumbnail {
  url: string;
  width?: number;
  height?: number;
}

interface YouTubeVideoContentDetails {
  duration: string;
  dimension: string;
  definition: string;
  caption: string;
  licensedContent: boolean;
  regionRestriction?: YouTubeVideoRegionRestriction;
  contentRating?: YouTubeVideoContentRating;
}

interface YouTubeVideoRegionRestriction {
  allowed?: string[];
  blocked?: string[];
}

interface YouTubeVideoContentRating {
  maybeEs?: string;
  rating: string;
}

interface YouTubeVideoStatus {
  privacyStatus: string;
  license: string;
  embeddable: boolean;
  publicStatsViewable: boolean;
}

interface YouTubeSearchMetadata {
  query: string;
  pageToken: string | null;
  maxResults: number;
}

serve(
  async (req) => {
    if (req.method === "OPTIONS") {
      return new Response(null, { headers: corsHeaders });
    }

    try {
      const supabaseClient = createClient(
        Deno.env.get("SUPABASE_URL")!,
        Deno.env.get("SUPABASE_ANON_KEY")!,
        { global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } } }
      );

      const { searchType, query, pageToken, maxResults, category } = await req.json();

      let supabaseQuery: any = supabaseClient
        .from("visible_profiles")
        .select("id, username, display_name, avatar_url")
        .eq("photo_visibility", "everyone");

      // If searching for channels, get the channel data
      if (searchType === "channel" && query) {
        const { data: channels, error } = await supabaseQuery
          .ilike("username", `%${query}%`)
          .limit(maxResults || 5);

        if (error) throw error;
        return new Response(
          JSON.stringify({ success: true, channels }),
          { headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }

      // Default: YouTube Data API search
      const apiKey = Deno.env.get("YOUTUBE_API_KEY");
      if (!apiKey) {
        return new Response(
          JSON.stringify({ error: "YouTube API key not configured" }),
          { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }

      const baseUrl = "https://www.googleapis.com/youtube/v3/search";
      const params = new URLSearchParams({
        key: apiKey,
        q: query || "",
        type: "video",
        part: "snippet,id,contentDetails,status",
        maxResults: (maxResults || 5).toString(),
        pageToken: pageToken || "",
      });

      const searchUrl = `${baseUrl}?${params.toString()}`;

      const searchResp = await fetch(searchUrl, {
        method: "GET",
        headers: {
          "Content-Type": "application/json",
        },
      });

      if (!searchResp.ok) {
        const errorText = await searchResp.text();
        return new Response(
          JSON.stringify({ error: "YouTube API error", detail: errorText }),
          { status: searchResp.status, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }

      const searchData: YouTubeSearchResponse = await searchResp.json();

      // Filter and enrich results
      const videos = searchData.items
        .filter((item): item is YouTubeVideoItem => item.id.kind === "youtube#video" && item.id.videoId)
        .map((item) => {
          const videoId = item.id.videoId;
          const snippet = item.snippet;

          // Check if embeddable and not private
          const status = item.status ?? {};
          if (status.privacyStatus !== "public" || !status.embeddable) {
            return null;
          }

          // Check duration - prefer shorter videos (Shorts style) but accept valid ones
          const duration = item.contentDetails?.duration;
          let parsedDuration = 0;
          if (duration) {
            // Parse ISO 8601 duration (PT#M#S or PT#H#M#S)
            const match = duration.match(/PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+(?:\.\d+)?)S)?/);
            if (match) {
              const hours = match[1] ? parseInt(match[1]) : 0;
              const minutes = match[2] ? parseInt(match[2]) : 0;
              const seconds = match[3] ? parseFloat(match[3]) : 0;
              parsedDuration = hours * 3600 + minutes * 60 + seconds;
            }
          }

          // Filter: prefer videos under 10 minutes for Shorts-style discovery
          // But allow up to 60 minutes
          if (parsedDuration > 3600) {
            return null; // Skip videos longer than 1 hour
          }

          return {
            videoId,
            title: snippet.title,
            description: snippet.description,
            channelTitle: snippet.channelTitle,
            thumbnailUrl: snippet.thumbnails?.high?.url || snippet.thumbnails?.medium?.url || snippet.thumbnails?.default?.url,
            publishedAt: snippet.publishedAt,
            duration: parsedDuration,
            durationString: duration,
            viewCount: item.statistics?.viewCount ?? 0,
            likeCount: item.statistics?.likeCount ?? 0,
            embeddable: status.embeddable,
          };
        })
        .filter((v): v is NonNullable<typeof v> => v !== null);

      return new Response(
        JSON.stringify({ 
          success: true, 
          videos,
          nextPageToken: searchData.nextPageToken,
          totalResults: searchData.pageInfo?.totalResults ?? videos.length
        }),
        { headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );

    } catch (error: any) {
      console.error("YouTube search function error:", error);
      return new Response(
        JSON.stringify({ error: error.message || "Internal server error" }),
        { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }
  }
);