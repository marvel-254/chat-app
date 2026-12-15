import 'package:bro_chat/models/mini_app.dart';
import 'package:bro_chat/services/archive_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _gameJson({
  String id = 'gs-1',
  String chatId = 'c1',
  String gameId = 'snakeit',
  String? player2,
  String? currentTurn,
  int p1 = 0,
  int p2 = 0,
  String status = 'active',
  String? winner,
}) =>
    {
      'id': id,
      'chat_id': chatId,
      'game_id': gameId,
      'player1_id': 'u1',
      'player2_id': player2,
      'current_turn_user_id': currentTurn,
      'player1_score': p1,
      'player2_score': p2,
      'status': status,
      'winner_id': winner,
      'created_at': '2026-12-23T00:00:00Z',
      'updated_at': '2026-12-23T00:00:00Z',
    };

Map<String, dynamic> _watchJson({
  String id = 'ws-1',
  String chatId = 'c1',
  String mediaId = 'movie-1',
  String title = 'A Movie',
  String? thumb,
  String host = 'u1',
  double pos = 12.5,
  bool playing = true,
}) =>
    {
      'id': id,
      'chat_id': chatId,
      'media_id': mediaId,
      'title': title,
      'thumbnail_url': thumb,
      'host_user_id': host,
      'playback_position': pos,
      'is_playing': playing,
      'created_at': '2026-12-23T00:00:00Z',
      'updated_at': '2026-12-23T00:00:00Z',
    };

void main() {
  group('GameSession', () {
    test('parses and round-trips JSON', () {
      final s = GameSession.fromJson(_gameJson());
      expect(s.id, 'gs-1');
      expect(s.chatId, 'c1');
      expect(s.gameId, 'snakeit');
      expect(s.player1Id, 'u1');
      expect(s.player2Id, isNull);
      expect(s.status, 'active');
      expect(s.isActive, isTrue);
      expect(s.isWaiting, isFalse);
      expect(s.isFinished, isFalse);
      expect(s.createdAt.isUtc, isTrue);

      final round = GameSession.fromJson(s.toJson());
      expect(round.id, s.id);
      expect(round.player1Id, s.player1Id);
      expect(round.player2Id, s.player2Id);
      expect(round.status, s.status);
    });

    test('joinable only when waiting with no second player', () {
      expect(GameSession.fromJson(_gameJson(status: 'waiting')).isOpenToJoin, isTrue);
      expect(
        GameSession.fromJson(_gameJson(status: 'waiting', player2: 'u2'))
            .isOpenToJoin,
        isFalse,
      );
      expect(
        GameSession.fromJson(_gameJson(status: 'active')).isOpenToJoin,
        isFalse,
      );
    });

    test('opponentOf resolves the other seat', () {
      final s = GameSession.fromJson(_gameJson(player2: 'u2', currentTurn: 'u1'));
      expect(s.opponentOf('u1'), 'u2');
      expect(s.opponentOf('u2'), 'u1');
      expect(s.opponentOf('u3'), isNull);
    });

    test('isTurnOf and scoreFor', () {
      final s = GameSession.fromJson(
        _gameJson(player2: 'u2', currentTurn: 'u2', p1: 3, p2: 7),
      );
      expect(s.isTurnOf('u2'), isTrue);
      expect(s.isTurnOf('u1'), isFalse);
      expect(s.scoreFor('u1'), 3);
      expect(s.scoreFor('u2'), 7);
      expect(s.scoreFor('u3'), 0);
    });

    test('finished with winner/draw', () {
      final won = GameSession.fromJson(
        _gameJson(status: 'finished', winner: 'u2', p1: 1, p2: 5),
      );
      expect(won.isFinished, isTrue);
      expect(won.winnerId, 'u2');

      final draw = GameSession.fromJson(_gameJson(status: 'finished'));
      expect(draw.winnerId, isNull);
    });
  });

  group('WatchSession', () {
    test('parses and round-trips JSON', () {
      final s = WatchSession.fromJson(_watchJson(pos: 90, playing: false));
      expect(s.id, 'ws-1');
      expect(s.mediaId, 'movie-1');
      expect(s.title, 'A Movie');
      expect(s.hostUserId, 'u1');
      expect(s.playbackPosition, 90);
      expect(s.isPlaying, isFalse);

      final round = WatchSession.fromJson(s.toJson());
      expect(round.id, s.id);
      expect(round.mediaId, s.mediaId);
      expect(round.playbackPosition, s.playbackPosition);
      expect(round.isPlaying, s.isPlaying);
    });

    test('defaults title when missing', () {
      final json = _watchJson()..remove('title');
      expect(WatchSession.fromJson(json).title, 'Untitled');
    });
  });

  group('content payloads', () {
    test('game challenge parses', () {
      final c = GameChallengeContent.parse(
        '{"session_id":"gs-1","game_id":"snakeit"}',
        'game_challenge_v1',
      );
      expect(c, isNotNull);
      expect(c!.sessionId, 'gs-1');
      expect(c.gameId, 'snakeit');
    });

    test('game challenge ignores wrong format', () {
      expect(
        GameChallengeContent.parse('{"session_id":"x"}', 'watch_party_v1'),
        isNull,
      );
    });

    test('game challenge tolerates bad JSON', () {
      expect(
        GameChallengeContent.parse('not json', 'game_challenge_v1'),
        isNull,
      );
    });

    test('watch party parses with optional thumbnail', () {
      final c = WatchPartyContent.parse(
        '{"session_id":"ws-1","media_id":"m1","title":"T","thumbnail_url":"u"}',
        'watch_party_v1',
      );
      expect(c, isNotNull);
      expect(c!.sessionId, 'ws-1');
      expect(c.thumbnailUrl, 'u');

      final noThumb = WatchPartyContent.parse(
        '{"session_id":"ws-1","media_id":"m1","title":"T"}',
        'watch_party_v1',
      );
      expect(noThumb!.thumbnailUrl, isNull);
    });
  });

  group('catalog', () {
    test('gameTitleFor resolves and falls back', () {
      expect(gameTitleFor('snakeit'), 'SnakeIt');
      expect(gameTitleFor('brickit'), 'BrickIt');
      expect(gameTitleFor('nope'), isNull);
    });

    test('MiniApp.byId and watchParty', () {
      expect(MiniApp.byId('hexgl')?.gameId, 'hexgl');
      expect(MiniApp.byId('watch'), same(MiniApp.watchParty));
      expect(MiniApp.byId('missing'), isNull);
      expect(MiniApp.games, hasLength(3));
    });

    test('ArchiveMedia round-trips', () {
      final m = ArchiveMedia(
        identifier: 'id1',
        title: 'Title',
        mediaUrl: 'https://archive.org/download/id1/x.mp4',
        thumbnailUrl: 'https://thumb',
      );
      final round = ArchiveMedia.fromJson(m.toJson());
      expect(round.identifier, 'id1');
      expect(round.mediaUrl, m.mediaUrl);
      expect(round.thumbnailUrl, 'https://thumb');
    });
  });
}