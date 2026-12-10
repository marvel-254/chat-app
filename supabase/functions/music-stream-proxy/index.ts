// supabase/functions/music-stream-proxy/index.ts
import { serve } from "https://deno.land/std@0.168.0/http/server.ts"
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
}

// Extract a stream URL from a provider response, handling the different
// response shapes used by audius-search (track.streamUrl) and catalog-search
// (results[].streamUrl). Returns null when no usable URL is present.
function extractStreamUrl(payload: any): string | null {
  if (!payload || typeof payload !== 'object') return null

  // Direct top-level streamUrl / stream_url (legacy shape).
  if (typeof payload.streamUrl === 'string' && payload.streamUrl) {
    return payload.streamUrl
  }
  if (typeof payload.stream_url === 'string' && payload.stream_url) {
    return payload.stream_url
  }

  // audius-search track shape: { success, track: { streamUrl } }
  if (payload.track && typeof payload.track === 'object') {
    const t = payload.track
    if (typeof t.streamUrl === 'string' && t.streamUrl) return t.streamUrl
    if (typeof t.stream_url === 'string' && t.stream_url) return t.stream_url
  }

  // catalog-search / audius-search list shape: { success, results: [ { streamUrl } ] }
  if (Array.isArray(payload.results)) {
    for (const item of payload.results) {
      if (!item || typeof item !== 'object') continue
      if (typeof item.streamUrl === 'string' && item.streamUrl) return item.streamUrl
      if (typeof item.stream_url === 'string' && item.stream_url) return item.stream_url
      if (typeof item.previewUrl === 'string' && item.previewUrl) return item.previewUrl
      if (typeof item.preview === 'string' && item.preview) return item.preview
    }
  }

  // Deezer/Apple raw preview shapes in responses
  if (typeof payload.previewUrl === 'string' && payload.previewUrl) return payload.previewUrl
  if (typeof payload.preview === 'string' && payload.preview) return payload.preview

  return null
}

serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders })
  }

  try {
    const supabaseClient = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_ANON_KEY') ?? '',
      { global: { headers: { Authorization: 'Bearer ' + (Deno.env.get('SUPABASE_ANON_KEY') ?? '') } } }
    )

    // Verify user is authenticated
    const { data: { user }, error: authError } = await supabaseClient.auth.getUser()
    if (authError || !user) {
      return new Response(JSON.stringify({ error: 'Unauthorized' }), {
        status: 401,
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      })
    }

    const { trackId, provider } = await req.json()
    
    if (!trackId || !provider) {
      return new Response(JSON.stringify({ error: 'trackId and provider required' }), {
        status: 400,
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      })
    }

    // Validate provider
    const allowedProviders = ['audius', 'deezer', 'itunes']
    if (!allowedProviders.includes(provider)) {
      return new Response(JSON.stringify({ error: 'Invalid provider' }), {
        status: 400,
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      })
    }

    // Call the provider-specific function to get the track and stream URL.
    const functionName = provider === 'audius' ? 'audius-search' : 'catalog-search'
    const { data: trackData, error: trackError } = await supabaseClient.functions.invoke(functionName, {
      body: { action: 'track', query: trackId, provider }
    })

    if (trackError || !trackData) {
      return new Response(JSON.stringify({ error: 'Track not found' }), {
        status: 404,
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      })
    }

    // Extract the stream URL from whatever response shape the provider returned.
    const streamUrl = extractStreamUrl(trackData)

    if (!streamUrl) {
      return new Response(JSON.stringify({ error: 'No stream URL available' }), {
        status: 404,
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      })
    }

    // Return signed URL with short TTL note
    // In production, you'd want to proxy through a Cloudflare Worker or similar
    return new Response(JSON.stringify({ 
      streamUrl,
      expiresIn: 300, // 5 minutes
      trackId,
      provider,
    }), {
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
    })

  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    return new Response(JSON.stringify({ error: message }), {
      status: 500,
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
    })
  }
})