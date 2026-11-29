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

  /// Shorts-style candidates. The API has no official Shorts flag, so the
  /// server filters to embeddable videos of 180 seconds or less.
  Future<DiscoverPage> shorts({
    required String query,
    String? pageToken,
    int maxResults = 8,
    String? category,
    String? regionCode,
  }) async {
    final data = await _invoker('youtube-search', {
      'searchType': 'shorts',
      'query': query,
      'pageToken': pageToken,
      'maxResults': maxResults,
      if (category != null) 'category': category,
      if (regionCode != null) 'regionCode': regionCode,
    });
    return _parse(data, maxDurationSeconds: 180);
  }

  Future<DiscoverPage> details({required String videoId}) async {
    final data = await _invoker('youtube-search', {
      'searchType': 'videos',
      'videoId': videoId,
    });
    return _parse(data);
  }

  DiscoverPage _parse(
    Map<String, dynamic> data, {
    int? maxDurationSeconds,
  }) {
    final raw = data['videos'] ?? data['items'] ?? const <dynamic>[];
    final videos = (raw is List ? raw : const <dynamic>[])
        .whereType<Map>()
        .map((item) => DiscoverVideo.fromJson(Map<String, dynamic>.from(item)))
        .where((video) =>
            video.isPlayableCandidate &&
            (maxDurationSeconds == null ||
                video.durationSeconds <= maxDurationSeconds))
        .toList(growable: false);
    return DiscoverPage(
      videos: videos,
      nextPageToken: data['nextPageToken'] as String?,
    );
  }
}
