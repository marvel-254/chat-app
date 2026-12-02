import 'package:flutter_test/flutter_test.dart';
import 'package:bro_chat/models/discover_video.dart';
import 'package:bro_chat/models/music_track.dart';
import 'package:bro_chat/services/providers/discover_repository.dart';
import 'package:bro_chat/services/providers/music_repository.dart';

void main() {
  test('discover repository sends the query through the server function',
      () async {
    String? seenName;
    Map<String, dynamic>? seenBody;
    final repo = DiscoverRepository(invoker: (name, body) async {
      seenName = name;
      seenBody = body;
      return {
        'videos': [
          {
            'videoId': 'abc',
            'title': 'A short',
            'channelTitle': 'Creator',
            'duration': 90,
            'embeddable': true,
            'thumbnailUrl': 'https://img.example/abc.jpg',
          },
        ],
        'nextPageToken': 'NEXT',
      };
    });

    final page = await repo.search(query: 'nairobi', pageToken: 'TOKEN');

    final body = seenBody!;
    expect(seenName, 'youtube-search');
    expect(body['searchType'], 'search');
    expect(body['query'], 'nairobi');
    expect(body['pageToken'], 'TOKEN');
    expect(page.nextPageToken, 'NEXT');
    expect(page.videos, hasLength(1));
    expect(page.videos.single.canonicalUrl,
        'https://www.youtube.com/watch?v=abc');
  });

  test('shorts search requests the shorts mode and drops long videos', () async {
    Map<String, dynamic>? seenBody;
    final repo = DiscoverRepository(invoker: (name, body) async {
      expect(name, 'youtube-search');
      seenBody = body;
      return {
        'videos': [
          {
            'videoId': 'short',
            'title': 'Short',
            'channelTitle': 'Creator',
            'duration': 45,
            'embeddable': true,
          },
          {
            'videoId': 'long',
            'title': 'Too long',
            'channelTitle': 'Creator',
            'duration': 300,
            'embeddable': true,
          },
        ],
        'nextPageToken': null,
      };
    });

    final page = await repo.shorts(query: 'nairobi', regionCode: 'KE');
    final body = seenBody!;
    expect(body['searchType'], 'shorts');
    expect(body['query'], 'nairobi');
    expect(body['regionCode'], 'KE');
    expect(page.videos.map((v) => v.videoId), ['short']);
  });

  test('discover repository drops candidates that cannot be played', () async {
    final repo = DiscoverRepository(invoker: (_, __) async => {
          'videos': [
            {'videoId': 'playable', 'duration': 30, 'embeddable': true},
            {'videoId': 'live', 'duration': 0, 'embeddable': true},
            {'videoId': 'blocked', 'duration': 30, 'embeddable': false},
            {'videoId': 'too-long', 'duration': 7200, 'embeddable': true},
            {'videoId': 'gone', 'duration': 30, 'embeddable': true, 'available': false},
          ],
        });

    final page = await repo.search(query: 'test');
    expect(page.videos.map((v) => v.videoId), ['playable']);
  });

  test('music repository keeps only streamable tracks', () async {
    Map<String, dynamic>? seenBody;
    final repo = MusicRepository(invoker: (name, body) async {
      expect(name, 'audius-search');
      seenBody = body;
      return {
        'results': [
          {
            'id': 'one',
            'title': 'First',
            'artist_name': 'Artist',
            'stream_url': 'https://audio.example/one',
          },
          {
            'id': 'two',
            'title': 'Preview only',
            'artist_name': 'Artist',
            'stream_url': 'https://audio.example/two',
            'preview_only': true,
          },
          {
            'id': 'three',
            'title': 'Unavailable',
            'artist_name': 'Artist',
            'stream_url': 'https://audio.example/three',
            'available': false,
          },
        ],
      };
    });

    final page = await repo.search(query: 'test', offset: 20);
    final body = seenBody!;
    expect(body['action'], 'search');
    expect(body['offset'], 20);
    expect(page.tracks.map((t) => t.id), ['one']);
  });

  test('trending passes an exact Audius genre to the edge function', () async {
    Map<String, dynamic>? seenBody;
    final repo = MusicRepository(invoker: (name, body) async {
      expect(name, 'audius-search');
      seenBody = body;
      return {'results': <dynamic>[]};
    });

    await repo.trending(genre: 'Hip-Hop/Rap');
    expect(seenBody!['action'], 'trending');
    expect(seenBody!['genre'], 'Hip-Hop/Rap');

    await repo.trending();
    expect(seenBody!.containsKey('genre'), isFalse);
  });

  test('deezer trending goes through the catalog function', () async {
    String? seenName;
    Map<String, dynamic>? seenBody;
    final repo = MusicRepository(invoker: (name, body) async {
      seenName = name;
      seenBody = body;
      return {
        'results': [
          {
            'id': '42',
            'title': 'Preview',
            'artist_name': 'Artist',
            'stream_url': 'https://preview.example/42',
            'provider': 'deezer',
            'previewOnly': false,
          },
        ],
      };
    });

    final page = await repo.trending(provider: MusicProvider.deezer, limit: 5);
    final body = seenBody!;
    expect(seenName, 'catalog-search');
    expect(body['provider'], 'deezer');
    expect(body['action'], 'trending');
    expect(body['limit'], 5);
    expect(page.tracks.single.provider, 'deezer');
    expect(page.tracks.single.previewOnly, isFalse);
  });

  test('itunes search goes through the catalog function', () async {
    Map<String, dynamic>? seenBody;
    final repo = MusicRepository(invoker: (name, body) async {
      expect(name, 'catalog-search');
      seenBody = body;
      return {'results': <dynamic>[]};
    });

    await repo.search(query: 'afrobeats', provider: MusicProvider.itunes);
    final body = seenBody!;
    expect(body['provider'], 'itunes');
    expect(body['action'], 'search');
    expect(body['query'], 'afrobeats');
  });

  test('library refresh keeps the provider stored on the track', () async {
    Map<String, dynamic>? seenBody;
    final repo = MusicRepository(invoker: (name, body) async {
      seenBody = body;
      return {
        'results': [
          {
            'id': '99',
            'title': 'Song',
            'artist_name': 'Artist',
            'stream_url': 'https://preview.example/99',
            'provider': 'itunes',
          },
        ],
      };
    });

    final refreshed = await repo.track(
      trackId: '99',
      provider: MusicProvider.itunes,
    );
    expect(seenBody!['provider'], 'itunes');
    expect(refreshed?.provider, 'itunes');
  });

  test('models round-trip the fields shared with stored references', () {
    final video = DiscoverVideo.fromJson({
      'videoId': 'xyz',
      'title': 'Title',
      'channelTitle': 'Channel',
      'duration': 45,
      'embeddable': true,
    });
    expect(DiscoverVideo.fromJson(video.toJson()).videoId, 'xyz');
    expect(video.isPlayableCandidate, isTrue);

    final track = MusicTrack.fromJson({
      'id': 'track-1',
      'title': 'Song',
      'artist_name': 'Singer',
      'stream_url': 'https://audio.example/track-1',
      'explicit_content': true,
    });
    final copy = MusicTrack.fromJson(track.toJson());
    expect(copy.id, 'track-1');
    expect(copy.artistName, 'Singer');
    expect(copy.explicit, isTrue);
    expect(copy.canStream, isTrue);

    final preview = MusicTrack.fromJson({
      'id': 'deezer-1',
      'title': 'Preview',
      'artist_name': 'Artist',
      'stream_url': 'https://preview.example/1',
      'provider': 'deezer',
      'preview_only': true,
    });
    final previewCopy = MusicTrack.fromJson(preview.toJson());
    expect(previewCopy.provider, 'deezer');
    expect(previewCopy.previewOnly, isTrue);
  });
}
