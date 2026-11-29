import '../../models/discover_video.dart';
import 'edge_client.dart';

/// YouTube Data API access through the server-side youtube-search function.
/// The feed is short-form candidate discovery, not an official Shorts replica.
class DiscoverRepository {
  DiscoverRepository({EdgeInvoker? invoker})
    : _invoker = invoker ?? supabaseEdgeInvoke;

  final EdgeInvoker _invoker;

  Future<DiscoverPage> search({
    required String query,
    String? pageToken,
    int maxResults = 8,
    String? category,
  }) async {
    final data = await _invoker('youtube-search', {
      'searchType': 'search',
      'query': query,
      'pageToken': pageToken,
      'maxResults': maxResults,
      if (category != null) 'category': category,
    });
    return _parse(data);
  }

  Future<DiscoverPage> details({required String videoId}) async {
    final data = await _invoker('youtube-search', {
      'searchType': 'videos',
      'videoId': videoId,
    });
    return _parse(data);
  }

  DiscoverPage _parse(Map<String, dynamic> data) {
    final raw = data['videos'] ?? data['items'] ?? const <dynamic>[];
    final videos = (raw is List ? raw : const <dynamic>[])
        .whereType<Map>()
        .map((item) => DiscoverVideo.fromJson(Map<String, dynamic>.from(item)))
        .where((video) => video.isPlayableCandidate)
        .toList(growable: false);
    return DiscoverPage(
      videos: videos,
      nextPageToken: data['nextPageToken'] as String?,
    );
  }
}
