/// Provider-neutral music reference. Stream URLs are NEVER exposed to the client.
/// Playback goes through a server-side proxy that fetches signed URLs on demand.
class MusicTrack {
  const MusicTrack({
    required this.id,
    required this.title,
    required this.artistName,
    this.artworkUrl,
    this.durationSeconds = 0,
    this.canonicalUrl = '',
    this.genre,
    this.explicit = false,
    this.plays = 0,
    this.likes = 0,
    this.available = true,
    this.provider = 'audius',
    this.previewOnly = false,
  });

  final String id;
  final String title;
  final String artistName;
  final String? artworkUrl;
  final int durationSeconds;
  final String canonicalUrl;
  // REMOVED: final String? streamUrl;  <-- NEVER expose to client
  final String? genre;
  final bool explicit;
  final int plays;
  final int likes;
  final bool available;
  final String provider;
  final bool previewOnly;

  /// A track can stream if it's available and has a stream URL (full or preview).
  /// Preview-only tracks (Deezer, Apple Music) have 30-second preview URLs.
  /// The actual stream URL is fetched on-demand via proxy.
  bool get canStream => available;

  /// Stable identity scoped by provider. External IDs may collide across providers.
  String get providerQualifiedId => '${provider}:$id';

  /// Equality based on provider-qualified ID.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MusicTrack && providerQualifiedId == other.providerQualifiedId;

  @override
  int get hashCode => providerQualifiedId.hashCode;

  factory MusicTrack.fromJson(Map<String, dynamic> json) {
    return MusicTrack(
      id: (json['id'] ?? json['trackId'] ?? json['external_track_id'])
              ?.toString() ??
          '',
      title: (json['title'] as String?) ?? '',
      artistName:
          (json['artistName'] as String?) ??
          (json['artist'] as String?) ??
          (json['artist_name'] as String?) ??
          '',
      artworkUrl:
          (json['artworkUrl'] as String?) ?? (json['artwork_url'] as String?),
      durationSeconds:
          (json['duration'] ?? json['duration_seconds']) is num
              ? ((json['duration'] ?? json['duration_seconds']) as num).toInt()
              : 0,
      canonicalUrl:
          (json['canonicalUrl'] as String?) ??
          (json['canonical_url'] as String?) ??
          '',
      // REMOVED: streamUrl parsing
      genre: (json['genre'] as String?),
      explicit:
          (json['explicit'] as bool?) ?? (json['explicit_content'] as bool?) ?? false,
      plays: (json['plays'] as num?)?.toInt() ?? 0,
      likes: (json['likes'] as num?)?.toInt() ?? 0,
      available: (json['available'] as bool?) ?? true,
      provider: (json['provider'] as String?) ?? 'audius',
      previewOnly:
          (json['previewOnly'] as bool?) ?? (json['preview_only'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'artistName': artistName,
    'artworkUrl': artworkUrl,
    'durationSeconds': durationSeconds,
    'canonicalUrl': canonicalUrl,
    // REMOVED: 'streamUrl': streamUrl,
    'genre': genre,
    'explicit': explicit,
    'plays': plays,
    'likes': likes,
    'available': available,
    'provider': provider,
    'previewOnly': previewOnly,
  };
}

class MusicArtist {
  const MusicArtist({
    required this.id,
    required this.username,
    required this.displayName,
    this.avatarUrl,
    this.coverUrl,
    this.verified = false,
  });

  final String id;
  final String username;
  final String displayName;
  final String? avatarUrl;
  final String? coverUrl;
  final bool verified;

  factory MusicArtist.fromJson(Map<String, dynamic> json) => MusicArtist(
    id: (json['id'] as String?) ?? '',
    username: (json['username'] as String?) ?? '',
    displayName:
        (json['displayName'] as String?) ??
        (json['display_name'] as String?) ??
        '',
    avatarUrl: (json['avatarUrl'] as String?) ?? (json['avatar_url'] as String?),
    coverUrl: (json['coverUrl'] as String?) ?? (json['cover_url'] as String?),
    verified: (json['verified'] as bool?) ?? false,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'username': username,
    'displayName': displayName,
    'avatarUrl': avatarUrl,
    'coverUrl': coverUrl,
    'verified': verified,
  };
}

class MusicSearchPage {
  const MusicSearchPage({required this.tracks, required this.artists});

  final List<MusicTrack> tracks;
  final List<MusicArtist> artists;
}
