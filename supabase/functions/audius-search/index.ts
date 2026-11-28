import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "npm:@supabase/supabase-js@2.89.0";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
};

interface AudiusTrack {
  id: string;
  title: string;
  artist_name: string;
  artwork_url: string;
  duration: number;
  canonical_url: string;
  stream_url?: string;
  genre?: string;
  explicit_content?: boolean;
  likes?: number;
  plays?: number;
  uri?: string;
}

interface AudiusArtist {
  id: string;
  username: string;
  display_name: string;
  avatar_url?: string;
  cover_url?: string;
  verified?: boolean;
}

interface AudiusTrendingResponse {
  tracks: AudiusTrack[];
  artists: AudiusArtist[];
  playlists?: any[];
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

      const { action, query, limit, offset } = await req.json();
      const limitNum = limit ?? 20;
      const offsetNum = offset ?? 0;

      // If no action or unknown action, return trending
      let endpoint = "search";

      if (action === "trending") {
        endpoint = "trending";
      } else if (action === "search") {
        endpoint = "search";
      } else if (action === "artist") {
        endpoint = "artist";
      } else if (action === "track") {
        endpoint = "track";
      }

      let supabaseQuery = supabaseClient.from("visible_profiles").select("id, username, display_name, avatar_url").eq("photo_visibility", "everyone");

      let response: any = { success: true, results: [] };

      if (endpoint === "trending") {
        // Call Audius API for trending tracks
        const audiusBase = "https://api.audius.co";
        const trendingUrl = `${audiusBase}/v1/tracks/popular?limit=${limitNum}&offset=${offsetNum}`;

        const trendingResp = await fetch(trendingUrl, {
          method: "GET",
          headers: {
            "Content-Type": "application/json",
            "Accept": "application/json",
          },
        });

        if (!trendingResp.ok) {
          // Fallback: return empty but don't crash
          return new Response(
            JSON.stringify({ success: true, results: [], fallback: true }),
            { headers: { ...corsHeaders, "Content-Type": "application/json" } }
          );
        }

        const trendingData: AudiusTrendingResponse = await trendingResp.json();

        response.results = (trendingData.tracks || []).map((track: AudiusTrack) => ({
          id: track.id,
          title: track.title,
          artist: track.artist_name,
          artworkUrl: track.artwork_url,
          duration: track.duration,
          canonicalUrl: track.canonical_url,
          streamUrl: track.stream_url,
          genre: track.genre,
          explicit: track.explicit_content,
          plays: track.plays,
          likes: track.likes,
        }));

        response.artists = (trendingData.artists || []).map((artist: AudiusArtist) => ({
          id: artist.id,
          username: artist.username,
          displayName: artist.display_name,
          avatarUrl: artist.avatar_url,
          coverUrl: artist.cover_url,
          verified: artist.verified,
        }));

      } else if (endpoint === "search") {
        const searchQuery = query || "";
        const audiusBase = "https://api.audius.co";
        const searchUrl = `${audiusBase}/v1/search?q=${encodeURIComponent(searchQuery)}&type=track&limit=${limitNum}&offset=${offsetNum}`;

        const searchResp = await fetch(searchUrl, {
          method: "GET",
          headers: {
            "Content-Type": "application/json",
            "Accept": "application/json",
          },
        });

        if (!searchResp.ok) {
          return new Response(
            JSON.stringify({ success: true, results: [], fallback: true }),
            { headers: { ...corsHeaders, "Content-Type": "application/json" } }
          );
        }

        const searchData: any = await searchResp.json();

        response.results = (searchData.tracks || []).map((track: any) => ({
          id: track.id,
          title: track.title,
          artist: track.artist_name,
          artworkUrl: track.artwork_url,
          duration: track.duration,
          canonicalUrl: track.canonical_url,
          streamUrl: track.stream_url,
          genre: track.genre,
          explicit: track.explicit_content,
          plays: track.plays,
          likes: track.likes,
        }));

        response.artists = (searchData.artists || []).map((artist: any) => ({
          id: artist.id,
          username: artist.username,
          displayName: artist.display_name,
          avatarUrl: artist.avatar_url,
          coverUrl: artist.cover_url,
          verified: artist.verified,
        }));

      } else if (endpoint === "artist") {
        const artistId = query;
        if (!artistId) {
          return new Response(
            JSON.stringify({ error: "Artist ID required" }),
            { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
          );
        }

        const audiusBase = "https://api.audius.co";
        const artistUrl = `${audiusBase}/v1/users/${artistId}`;

        const artistResp = await fetch(artistUrl, {
          method: "GET",
          headers: {
            "Content-Type": "application/json",
            "Accept": "application/json",
          },
        });

        if (!artistResp.ok) {
          return new Response(
            JSON.stringify({ error: "Artist not found" }),
            { status: 404, headers: { ...corsHeaders, "Content-Type": "application/json" } }
          );
        }

        const artistData: any = await artistResp.json();

        response.artist = {
          id: artistData.id,
          username: artistData.username,
          displayName: artistData.display_name,
          avatarUrl: artistData.avatar_url,
          coverUrl: artistData.cover_url,
          verified: artistData.verified,
          bio: artistData.bio,
          stats: artistData.stats,
        };

        // Get artist's tracks
        const tracksUrl = `${audiusBase}/v1/users/${artistId}/tracks?limit=${limitNum}`;
        const tracksResp = await fetch(tracksUrl, {
          method: "GET",
          headers: {
            "Content-Type": "application/json",
            "Accept": "application/json",
          },
        });

        if (tracksResp.ok) {
          const tracksData: any = await tracksResp.json();
          response.artistTracks = (tracksData.tracks || []).map((track: any) => ({
            id: track.id,
            title: track.title,
            artist: track.artist_name,
            artworkUrl: track.artwork_url,
            duration: track.duration,
            canonicalUrl: track.canonical_url,
            streamUrl: track.stream_url,
            genre: track.genre,
            explicit: track.explicit_content,
          }));
        }

      } else if (endpoint === "track") {
        const trackId = query;
        if (!trackId) {
          return new Response(
            JSON.stringify({ error: "Track ID required" }),
            { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
          );
        }

        const audiusBase = "https://api.audius.co";
        const trackUrl = `${audiusBase}/v1/tracks/${trackId}`;

        const trackResp = await fetch(trackUrl, {
          method: "GET",
          headers: {
            "Content-Type": "application/json",
            "Accept": "application/json",
          },
        });

        if (!trackResp.ok) {
          return new Response(
            JSON.stringify({ error: "Track not found" }),
            { status: 404, headers: { ...corsHeaders, "Content-Type": "application/json" } }
          );
        }

        const trackData: any = await trackResp.json();

        response.track = {
          id: trackData.id,
          title: trackData.title,
          artist: trackData.artist_name,
          artworkUrl: trackData.artwork_url,
          duration: trackData.duration,
          canonicalUrl: trackData.canonical_url,
          streamUrl: trackData.stream_url,
          genre: trackData.genre,
          explicit: trackData.explicit_content,
          likes: trackData.likes,
          plays: trackData.plays,
        };
      }

      return new Response(
        JSON.stringify(response),
        { headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );

    } catch (error: any) {
      console.error("Audius search function error:", error);
      return new Response(
        JSON.stringify({ error: error.message || "Internal server error" }),
        { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }
  }
);