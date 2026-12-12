import 'edge_client.dart';

/// Client for the music stream proxy Edge Function.
/// Never exposes provider signed URLs to the client.
class MusicStreamProxy {
  MusicStreamProxy({EdgeInvoker? invoker})
      : _invoker = invoker ?? supabaseEdgeInvoke;

  final EdgeInvoker _invoker;

  /// Get a short-lived, proxied stream URL for a track.
  /// Returns a URL that expires in ~5 minutes and is bound to the current session.
  Future<String?> getStreamUrl({
    required String trackId,
    required String provider,
  }) async {
    try {
      final result = await _invoker('music-stream-proxy', {
        'trackId': trackId,
        'provider': provider,
      });
      return result['streamUrl'] as String?;
    } catch (e) {
      // Log but don't throw - caller handles null
      return null;
    }
  }

  /// Refresh a stream URL (used when signed URL expires during playback)
  Future<String?> refreshStreamUrl({
    required String trackId,
    required String provider,
  }) async {
    return getStreamUrl(trackId: trackId, provider: provider);
  }
}