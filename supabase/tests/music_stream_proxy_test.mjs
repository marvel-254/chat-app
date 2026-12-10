import assert from 'node:assert/strict';

// Test the extractStreamUrl function logic in isolation
// This replicates the TypeScript function in JavaScript for testing.

function extractStreamUrl(payload) {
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

function assertEqual(actual, expected, msg) {
  if (actual !== expected) {
    throw new Error(`${msg}: expected "${expected}", got "${actual}"`)
  }
}

console.log('Testing extractStreamUrl...')

// Test 1: Direct top-level streamUrl (legacy shape)
assertEqual(
  extractStreamUrl({ streamUrl: 'https://example.com/stream.mp3' }),
  'https://example.com/stream.mp3',
  'direct streamUrl'
)

// Test 2: Direct top-level stream_url (legacy shape)
assertEqual(
  extractStreamUrl({ stream_url: 'https://example.com/stream.mp3' }),
  'https://example.com/stream.mp3',
  'direct stream_url'
)

// Test 3: audius-search track shape
assertEqual(
  extractStreamUrl({
    success: true,
    track: { streamUrl: 'https://audius.co/stream/123' }
  }),
  'https://audius.co/stream/123',
  'audius-search track.streamUrl'
)

// Test 4: audius-search track shape with stream_url
assertEqual(
  extractStreamUrl({
    success: true,
    track: { stream_url: 'https://audius.co/stream/456' }
  }),
  'https://audius.co/stream/456',
  'audius-search track.stream_url'
)

// Test 5: catalog-search list shape with streamUrl
assertEqual(
  extractStreamUrl({
    success: true,
    results: [
      { streamUrl: 'https://deezer.com/preview/123' },
      { streamUrl: 'https://apple.com/preview/456' }
    ]
  }),
  'https://deezer.com/preview/123',
  'catalog-search results[].streamUrl'
)

// Test 6: catalog-search list shape with stream_url
assertEqual(
  extractStreamUrl({
    success: true,
    results: [
      { stream_url: 'https://deezer.com/preview/123' }
    ]
  }),
  'https://deezer.com/preview/123',
  'catalog-search results[].stream_url'
)

// Test 7: catalog-search list shape with previewUrl
assertEqual(
  extractStreamUrl({
    success: true,
    results: [
      { previewUrl: 'https://deezer.com/preview/789' }
    ]
  }),
  'https://deezer.com/preview/789',
  'catalog-search results[].previewUrl'
)

// Test 8: catalog-search list shape with preview
assertEqual(
  extractStreamUrl({
    success: true,
    results: [
      { preview: 'https://apple.com/preview/999' }
    ]
  }),
  'https://apple.com/preview/999',
  'catalog-search results[].preview'
)

// Test 9: Top-level previewUrl
assertEqual(
  extractStreamUrl({ previewUrl: 'https://example.com/preview.mp3' }),
  'https://example.com/preview.mp3',
  'top-level previewUrl'
)

// Test 10: Top-level preview
assertEqual(
  extractStreamUrl({ preview: 'https://example.com/preview.mp3' }),
  'https://example.com/preview.mp3',
  'top-level preview'
)

// Test 11: Null/undefined payloads
assertEqual(extractStreamUrl(null), null, 'null payload')
assertEqual(extractStreamUrl(undefined), null, 'undefined payload')
assertEqual(extractStreamUrl('string'), null, 'string payload')
assertEqual(extractStreamUrl(123), null, 'number payload')

// Test 12: Empty results array
assertEqual(
  extractStreamUrl({ success: true, results: [] }),
  null,
  'empty results array'
)

// Test 13: Missing fields
assertEqual(
  extractStreamUrl({ success: true, results: [{ id: 1 }] }),
  null,
  'no streamUrl in results'
)

console.log('All tests passed!')