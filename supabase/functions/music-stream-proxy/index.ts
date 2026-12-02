// supabase/functions/music-stream-proxy/index.ts
import { serve } from "https://deno.land/std@0.168.0/http/server.ts"
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
}

serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders })
  }

  try {
    const supabaseClient = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_ANON_KEY') ?? '',
      { global: { headers: { Authorization: req.headers.get('Authorization')! } } }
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

    // Call the provider-specific function to get signed URL
    const functionName = provider === 'audius' ? 'audius-search' : 'catalog-search'
    const { data: trackData, error: trackError } = await supabaseClient.functions.invoke(functionName, {
      body: { action: 'track', query: trackId }
    })

    if (trackError || !trackData) {
      return new Response(JSON.stringify({ error: 'Track not found' }), {
        status: 404,
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      })
    }

    // Extract stream URL from provider response
    const streamUrl = trackData.streamUrl || trackData.stream_url
    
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