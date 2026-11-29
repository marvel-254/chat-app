/// Provider-neutral discovered video reference. No media is downloaded or hosted.
class DiscoverVideo {
  const DiscoverVideo({
    required this.videoId,
    required this.title,
    required this.creatorName,
    this.description = '',
    this.thumbnailUrl,
    this.canonicalUrl = '',
    this.publishedAt,
    this.durationSeconds = 0,
    this.viewCount = 0,
    this.likeCount = 0,
    this.embeddable = false,
    this.available = true,
    this.provider = 'youtube',
  });

  final String videoId;
  final String title;
  final String creatorName;
  final String description;
  final String? thumbnailUrl;
  final String canonicalUrl;
  final DateTime? publishedAt;
  final int durationSeconds;
  final int viewCount;
  final int likeCount;
  final bool embeddable;
  final bool available;
  final String provider;

  String get embedUrl => 'https://www.youtube.com/embed/$videoId?rel=0';

  /// True when the candidate is safe to present in a vertical feed.
  bool get isPlayableCandidate =>
      available &&
      embeddable &&
      durationSeconds > 0 &&
      durationSeconds <= 3600;

  factory DiscoverVideo.fromJson(Map<String, dynamic> json) {
    final id = (json['videoId'] ?? json['id'])?.toString() ?? '';
    return DiscoverVideo(
      videoId: id,
      title: (json['title'] as String?) ?? '',
      creatorName:
          (json['creatorName'] as String?) ??
          (json['channelTitle'] as String?) ??
          '',
      description: (json['description'] as String?) ?? '',
      thumbnailUrl: json['thumbnailUrl'] as String?,
      canonicalUrl:
          (json['canonicalUrl'] as String?) ??
          'https://www.youtube.com/watch?v=$id',
      publishedAt: json['publishedAt'] == null
          ? null
          : DateTime.tryParse(json['publishedAt'] as String),
      durationSeconds: (json['duration'] ?? json['durationSeconds']) is num
          ? ((json['duration'] ?? json['durationSeconds']) as num).toInt()
          : 0,
      viewCount: (json['viewCount'] as num?)?.toInt() ?? 0,
      likeCount: (json['likeCount'] as num?)?.toInt() ?? 0,
      embeddable: (json['embeddable'] as bool?) ?? false,
      available: (json['available'] as bool?) ?? true,
      provider: (json['provider'] as String?) ?? 'youtube',
    );
  }

  Map<String, dynamic> toJson() => {
    'videoId': videoId,
    'title': title,
    'creatorName': creatorName,
    'description': description,
    'thumbnailUrl': thumbnailUrl,
    'canonicalUrl': canonicalUrl,
    'publishedAt': publishedAt?.toIso8601String(),
    'durationSeconds': durationSeconds,
    'viewCount': viewCount,
    'likeCount': likeCount,
    'embeddable': embeddable,
    'available': available,
    'provider': provider,
  };
}

class DiscoverPage {
  const DiscoverPage({
    required this.videos,
    this.nextPageToken,
  });

  final List<DiscoverVideo> videos;
  final String? nextPageToken;
}
