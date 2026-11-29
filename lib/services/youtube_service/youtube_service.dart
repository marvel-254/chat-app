import '../../models/discover_video.dart';
import '../providers/discover_repository.dart';

/// Compatibility model used by the current Discover screen. The provider-neutral
/// source of truth is [DiscoverVideo].
class YouTubeVideo {
  const YouTubeVideo({
    required this.videoId,
    required this.title,
    required this.description,
    required this.channelTitle,
    required this.thumbnailUrl,
    required this.publishedAt,
    required this.durationSeconds,
    required this.viewCount,
    required this.likeCount,
    required this.embeddable,
  });

  final String videoId;
  final String title;
  final String description;
  final String channelTitle;
  final String thumbnailUrl;
  final DateTime publishedAt;
  final int durationSeconds;
  final int viewCount;
  final int likeCount;
  final bool embeddable;

  factory YouTubeVideo.fromDiscover(DiscoverVideo video) => YouTubeVideo(
    videoId: video.videoId,
    title: video.title,
    description: video.description,
    channelTitle: video.creatorName,
    thumbnailUrl: video.thumbnailUrl ?? '',
    publishedAt: video.publishedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    durationSeconds: video.durationSeconds,
    viewCount: video.viewCount,
    likeCount: video.likeCount,
    embeddable: video.embeddable,
  );

  factory YouTubeVideo.fromMap(Map<String, dynamic> map) =>
      YouTubeVideo.fromDiscover(DiscoverVideo.fromJson(map));

  Map<String, dynamic> toMap() => DiscoverVideo(
    videoId: videoId,
    title: title,
    description: description,
    creatorName: channelTitle,
    thumbnailUrl: thumbnailUrl,
    publishedAt: publishedAt,
    durationSeconds: durationSeconds,
    viewCount: viewCount,
    likeCount: likeCount,
    embeddable: embeddable,
  ).toJson();

  String get videoUrl => 'https://www.youtube.com/watch?v=$videoId';
  String get embedUrl => 'https://www.youtube.com/embed/$videoId?rel=0';
}

class YouTubeSearchQuery {
  const YouTubeSearchQuery({
    required this.query,
    this.pageToken,
    this.maxResults = 8,
    this.category,
  });

  final String query;
  final String? pageToken;
  final int maxResults;
  final String? category;
}

/// Thin facade over [DiscoverRepository]. Provider credentials stay in the
/// Edge Function; the legacy key argument is accepted for source compatibility
/// and intentionally ignored.
class YouTubeService {
  YouTubeService({
    String? youtubeApiKey,
    DiscoverRepository? repository,
  }) : _repository = repository ?? DiscoverRepository();

  final DiscoverRepository _repository;

  String? nextPageToken;

  Future<List<YouTubeVideo>> search({
    required String query,
    String? pageToken,
    int maxResults = 8,
    String? category,
  }) async {
    final page = await _repository.search(
      query: query,
      pageToken: pageToken,
      maxResults: maxResults,
      category: category,
    );
    nextPageToken = page.nextPageToken;
    return page.videos.map(YouTubeVideo.fromDiscover).toList(growable: false);
  }

  Future<YouTubeVideo?> getVideoById(String videoId) async {
    final page = await _repository.details(videoId: videoId);
    if (page.videos.isEmpty) return null;
    return YouTubeVideo.fromDiscover(page.videos.first);
  }

  Future<List<YouTubeVideo>> getTrending({
    String? category,
    int maxResults = 10,
  }) {
    final queries = {
      'music': 'music videos hit',
      'comedy': 'funny comedy',
      'technology': 'technology news',
      'gaming': 'gaming gameplay',
      'education': 'learning education',
      'sports': 'sports highlights',
      'lifestyle': 'lifestyle vlog',
      'entertainment': 'entertainment',
      'news': 'news today',
      'kenyan': 'Kenya African',
    };
    return search(
      query: queries[category ?? 'entertainment'] ?? 'trending videos',
      maxResults: maxResults,
      category: category,
    );
  }

  Future<bool> isVideoPlayable(String videoId) async {
    final video = await getVideoById(videoId);
    return video != null && video.embeddable && video.durationSeconds > 0;
  }
}
