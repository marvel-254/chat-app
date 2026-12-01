import '../../models/music_track.dart';
import '../providers/music_repository.dart';

/// Compatibility model used by the current Music screen. The provider-neutral
/// source of truth is [MusicTrack]. Stream URLs are NEVER exposed to the client.
/// Playback goes through a server-side proxy via [MusicPlayerController].
class AudiusTrack {
  const AudiusTrack({
    required this.id,
    required this.title,
    required this.artistName,
    this.artworkUrl,
    required this.durationSeconds,
    required this.canonicalUrl,
    this.genre,
    this.explicitContent,
    this.likes,
    this.plays,
  });

  final String id;
  final String title;
  final String artistName;
  final String? artworkUrl;
  final int durationSeconds;
  final String canonicalUrl;
  // REMOVED: final String? streamUrl;  <-- NEVER expose to client
  final String? genre;
  final bool? explicitContent;
  final int? likes;
  final int? plays;

  factory AudiusTrack.fromMusic(MusicTrack track) => AudiusTrack(
    id: track.id,
    title: track.title,
    artistName: track.artistName,
    artworkUrl: track.artworkUrl,
    durationSeconds: track.durationSeconds,
    canonicalUrl: track.canonicalUrl,
    // REMOVED: streamUrl: track.streamUrl,
    genre: track.genre,
    explicitContent: track.explicit,
    likes: track.likes,
    plays: track.plays,
  );

  factory AudiusTrack.fromMap(Map<String, dynamic> map) =>
      AudiusTrack.fromMusic(MusicTrack.fromJson(map));

  Map<String, dynamic> toMap() => MusicTrack(
    id: id,
    title: title,
    artistName: artistName,
    artworkUrl: artworkUrl,
    durationSeconds: durationSeconds,
    canonicalUrl: canonicalUrl,
    // REMOVED: streamUrl: streamUrl,
    genre: genre,
    explicit: explicitContent ?? false,
    likes: likes ?? 0,
    plays: plays ?? 0,
  ).toJson();

  String get shareUrl => canonicalUrl;
  // Playback now goes through MusicPlayerController proxy, not direct URLs
  String get playUrl => canonicalUrl;
  
  bool get canStream => canonicalUrl.isNotEmpty;
}

class AudiusArtist {
  const AudiusArtist({
    required this.id,
    required this.username,
    required this.displayName,
    this.avatarUrl,
    this.coverUrl,
    required this.verified,
  });

  final String id;
  final String username;
  final String displayName;
  final String? avatarUrl;
  final String? coverUrl;
  final bool verified;

  factory AudiusArtist.fromMusic(MusicArtist artist) => AudiusArtist(
    id: artist.id,
    username: artist.username,
    displayName: artist.displayName,
    avatarUrl: artist.avatarUrl,
    coverUrl: artist.coverUrl,
    verified: artist.verified,
  );

  factory AudiusArtist.fromMap(Map<String, dynamic> map) =>
      AudiusArtist.fromMusic(MusicArtist.fromJson(map));

  Map<String, dynamic> toMap() => MusicArtist(
    id: id,
    username: username,
    displayName: displayName,
    avatarUrl: avatarUrl,
    coverUrl: coverUrl,
    verified: verified,
  ).toJson();
}

class AudiusSearchQuery {
  const AudiusSearchQuery({
    required this.query,
    this.limit = 20,
    this.offset = 0,
  });

  final String query;
  final int limit;
  final int offset;
}

/// Thin facade over [MusicRepository]. Streaming URLs are supplied by the
/// Edge Function at request time and are never persisted.
class AudiusService {
  AudiusService({MusicRepository? repository})
    : _repository = repository ?? MusicRepository();

  final MusicRepository _repository;

  Future<(List<AudiusTrack> tracks, List<AudiusArtist> artists)> search({
    required String query,
    int limit = 20,
    int offset = 0,
  }) async {
    final page = await _repository.search(
      query: query,
      limit: limit,
      offset: offset,
    );
    return (
      page.tracks.map(AudiusTrack.fromMusic).toList(growable: false),
      page.artists.map(AudiusArtist.fromMusic).toList(growable: false),
    );
  }

  Future<List<AudiusTrack>> getTrending({int limit = 20, int offset = 0}) async {
    final page = await _repository.trending(limit: limit, offset: offset);
    return page.tracks.map(AudiusTrack.fromMusic).toList(growable: false);
  }

  Future<AudiusArtist?> getArtist({required String artistId}) async {
    final artist = await _repository.artist(artistId: artistId);
    return artist == null ? null : AudiusArtist.fromMusic(artist);
  }

  Future<AudiusTrack?> getTrack({required String trackId}) async {
    final track = await _repository.track(trackId: trackId);
    return track == null ? null : AudiusTrack.fromMusic(track);
  }

  Future<List<AudiusTrack>> getArtistTracks({
    required String artistId,
    int limit = 20,
    int offset = 0,
  }) async {
    final page = await _repository.artistTracks(
      artistId: artistId,
      limit: limit,
      offset: offset,
    );
    return page.tracks.map(AudiusTrack.fromMusic).toList(growable: false);
  }

  Future<bool> isTrackAvailable(String trackId) async {
    final track = await getTrack(trackId: trackId);
    return track != null && track.canonicalUrl.isNotEmpty && track.canStream;
  }

  void dispose() {}
}
