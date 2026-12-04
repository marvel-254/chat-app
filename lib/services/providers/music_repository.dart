import '../../models/music_track.dart';
import 'edge_client.dart';

/// Catalogue providers exposed in the Music tab. Audius is the only source
/// with full stream URLs; Deezer and Apple Music supply 30-second previews.
enum MusicProvider {
  audius('audius'),
  deezer('deezer'),
  itunes('itunes');

  const MusicProvider(this.wireName);

  final String wireName;

  static MusicProvider from(String? value) {
    for (final provider in values) {
      if (provider.wireName == value) return provider;
    }
    return MusicProvider.audius;
  }

  String get label => switch (this) {
        MusicProvider.audius => 'Audius',
        MusicProvider.deezer => 'Deezer',
        MusicProvider.itunes => 'Apple Music',
      };

  bool get previewOnly => this != MusicProvider.audius;
}

/// Provider-neutral catalogue access through server-side Edge Functions.
class MusicRepository {
  MusicRepository({EdgeInvoker? invoker})
    : _invoker = invoker ?? supabaseEdgeInvoke;

  final EdgeInvoker _invoker;

  Future<MusicSearchPage> trending({
    int limit = 20,
    int offset = 0,
    String? genre,
    MusicProvider provider = MusicProvider.audius,
  }) async {
    if (provider == MusicProvider.audius) {
      final body = <String, dynamic>{
        'action': 'trending',
        'limit': limit,
        'offset': offset,
      };
      if (genre != null && genre.isNotEmpty) body['genre'] = genre;
      return _parse(await _invoker('audius-search', body));
    }
    return _parse(await _invoker('catalog-search', {
      'provider': provider.wireName,
      'action': 'trending',
      'limit': limit,
      'offset': offset,
      if (genre != null && genre.isNotEmpty) 'genre': genre,
    }));
  }

  Future<MusicSearchPage> search({
    required String query,
    int limit = 20,
    int offset = 0,
    MusicProvider provider = MusicProvider.audius,
  }) async {
    if (provider == MusicProvider.audius) {
      return _parse(await _invoker('audius-search', {
        'action': 'search',
        'query': query,
        'limit': limit,
        'offset': offset,
      }));
    }
    return _parse(await _invoker('catalog-search', {
      'provider': provider.wireName,
      'action': 'search',
      'query': query,
      'limit': limit,
      'offset': offset,
    }));
  }

  Future<MusicTrack?> track({
    required String trackId,
    MusicProvider provider = MusicProvider.audius,
  }) async {
    if (provider == MusicProvider.audius) {
      final data = await _invoker('audius-search', {
        'action': 'track',
        'query': trackId,
      });
      final single = data['track'];
      if (single is Map) {
        return MusicTrack.fromJson(Map<String, dynamic>.from(single));
      }
      final results = _parse(data).tracks;
      return results.isEmpty ? null : results.first;
    }
    final data = await _invoker('catalog-search', {
      'provider': provider.wireName,
      'action': 'track',
      'query': trackId,
    });
    final results = _parse(data).tracks;
    return results.isEmpty ? null : results.first;
  }

  Future<MusicArtist?> artist({required String artistId}) async {
    final data = await _invoker('audius-search', {
      'action': 'artist',
      'query': artistId,
    });
    final single = data['artist'];
    if (single is Map) {
      return MusicArtist.fromJson(Map<String, dynamic>.from(single));
    }
    final artists = _parse(data).artists;
    return artists.isEmpty ? null : artists.first;
  }

  Future<MusicSearchPage> artistTracks({
    required String artistId,
    int limit = 20,
    int offset = 0,
  }) async {
    final data = await _invoker('audius-search', {
      'action': 'artist',
      'query': artistId,
      'limit': limit,
      'offset': offset,
    });
    return _parse(data);
  }

  MusicSearchPage _parse(Map<String, dynamic> data) {
    final rawTracks = data['results'] ??
        data['artistTracks'] ??
        data['tracks'] ??
        data['videos'] ??
        const <dynamic>[];
    final tracks = (rawTracks is List ? rawTracks : const <dynamic>[])
        .whereType<Map>()
        .map((item) => MusicTrack.fromJson(Map<String, dynamic>.from(item)))
        .where((track) => track.available)
        .toList(growable: false);
    final rawArtists = data['artists'] ?? const <dynamic>[];
    final artists = (rawArtists is List ? rawArtists : const <dynamic>[])
        .whereType<Map>()
        .map((item) => MusicArtist.fromJson(Map<String, dynamic>.from(item)))
        .toList(growable: false);
    return MusicSearchPage(tracks: tracks, artists: artists);
  }
}
