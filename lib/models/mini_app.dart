/// Models for the in-chat "Apps & Bots" mini apps (#241 games, #242 watch parties).
///
/// Game sessions are turn-based two-player matches persisted in
/// `public.game_sessions`; watch parties are synchronized playback sessions in
/// `public.watch_sessions`. Both are linked from interactive chat cards
/// (`game_challenge_v1` / `watch_party_v1` message content) that carry only a
/// session id and public metadata — the live state stays in the RLS-protected
/// session tables and is synced with Supabase Realtime.
import 'dart:convert';

import 'package:flutter/material.dart';

import '../services/legacy_message_codec.dart';
import 'profile.dart' show Message;

/// A turn-based two-player game session (#241).
class GameSession {
  const GameSession({
    required this.id,
    required this.chatId,
    required this.gameId,
    required this.player1Id,
    this.player2Id,
    this.currentTurnUserId,
    this.player1Score = 0,
    this.player2Score = 0,
    this.status = 'waiting',
    this.winnerId,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String chatId;
  final String gameId;
  final String player1Id;
  final String? player2Id;
  final String? currentTurnUserId;
  final int player1Score;
  final int player2Score;
  final String status;

  /// Null when the game is finished with no winner (draw), otherwise the
  /// user id of the winner.
  final String? winnerId;

  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isWaiting => status == 'waiting';
  bool get isActive => status == 'active';
  bool get isFinished => status == 'finished';

  bool get isOpenToJoin => isWaiting && player2Id == null;

  /// The other player in [userId]'s seat, or null.
  String? opponentOf(String userId) {
    if (player1Id == userId) return player2Id;
    if (player2Id == userId) return player1Id;
    return null;
  }

  bool isTurnOf(String userId) => currentTurnUserId == userId;

  int scoreFor(String userId) {
    if (player1Id == userId) return player1Score;
    if (player2Id == userId) return player2Score;
    return 0;
  }

  factory GameSession.fromJson(Map<String, dynamic> json) => GameSession(
        id: json['id'] as String,
        chatId: json['chat_id'] as String,
        gameId: json['game_id'] as String,
        player1Id: json['player1_id'] as String,
        player2Id: json['player2_id'] as String?,
        currentTurnUserId: json['current_turn_user_id'] as String?,
        player1Score: (json['player1_score'] as int?) ?? 0,
        player2Score: (json['player2_score'] as int?) ?? 0,
        status: json['status'] as String? ?? 'waiting',
        winnerId: json['winner_id'] as String?,
        createdAt: DateTime.parse(json['created_at'] as String),
        updatedAt: DateTime.parse(json['updated_at'] as String),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'chat_id': chatId,
        'game_id': gameId,
        'player1_id': player1Id,
        'player2_id': player2Id,
        'current_turn_user_id': currentTurnUserId,
        'player1_score': player1Score,
        'player2_score': player2Score,
        'status': status,
        'winner_id': winnerId,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };
}

/// A synchronized playback session (#242).
class WatchSession {
  const WatchSession({
    required this.id,
    required this.chatId,
    required this.mediaId,
    required this.title,
    this.thumbnailUrl,
    required this.hostUserId,
    this.playbackPosition = 0,
    this.isPlaying = false,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String chatId;
  final String mediaId;
  final String title;
  final String? thumbnailUrl;
  final String hostUserId;
  final double playbackPosition;
  final bool isPlaying;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory WatchSession.fromJson(Map<String, dynamic> json) => WatchSession(
        id: json['id'] as String,
        chatId: json['chat_id'] as String,
        mediaId: json['media_id'] as String,
        title: json['title'] as String? ?? 'Untitled',
        thumbnailUrl: json['thumbnail_url'] as String?,
        hostUserId: json['host_user_id'] as String,
        playbackPosition: (json['playback_position'] as num?)?.toDouble() ?? 0,
        isPlaying: json['is_playing'] as bool? ?? false,
        createdAt: DateTime.parse(json['created_at'] as String),
        updatedAt: DateTime.parse(json['updated_at'] as String),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'chat_id': chatId,
        'media_id': mediaId,
        'title': title,
        'thumbnail_url': thumbnailUrl,
        'host_user_id': hostUserId,
        'playback_position': playbackPosition,
        'is_playing': isPlaying,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };
}

/// The payload embedded in a `game_challenge_v1` chat message.
class GameChallengeContent {
  const GameChallengeContent({required this.sessionId, required this.gameId});

  final String sessionId;
  final String gameId;

  factory GameChallengeContent.fromJson(Map<String, dynamic> json) =>
      GameChallengeContent(
        sessionId: json['session_id'] as String,
        gameId: json['game_id'] as String? ?? '',
      );

  static GameChallengeContent? parse(String content, String contentFormat) {
    if (contentFormat != LegacyMessageCodec.gameChallenge) return null;
    try {
      return GameChallengeContent.fromJson(
          jsonDecode(content) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }
}

/// The payload embedded in a `watch_party_v1` chat message.
class WatchPartyContent {
  const WatchPartyContent({
    required this.sessionId,
    required this.mediaId,
    required this.title,
    this.thumbnailUrl,
  });

  final String sessionId;
  final String mediaId;
  final String title;
  final String? thumbnailUrl;

  factory WatchPartyContent.fromJson(Map<String, dynamic> json) => WatchPartyContent(
        sessionId: json['session_id'] as String,
        mediaId: json['media_id'] as String,
        title: json['title'] as String? ?? 'Untitled',
        thumbnailUrl: json['thumbnail_url'] as String?,
      );

  static WatchPartyContent? parse(String content, String contentFormat) {
    if (contentFormat != LegacyMessageCodec.watchParty) return null;
    try {
      return WatchPartyContent.fromJson(
          jsonDecode(content) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }
}

/// A browsable mini app entry in the Apps & Bots hub (#240/#242).
class MiniApp {
  const MiniApp({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.isGame,
    this.gameId,
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;

  /// Whether opening this app starts a two-player game session (true) or a
  /// watch-party movie browser (false).
  final bool isGame;

  /// The game id used when creating a game session (null for watch party).
  final String? gameId;

  static const List<MiniApp> games = [
    MiniApp(
      id: 'snakeit',
      title: 'SnakeIt',
      subtitle: 'Classic snake, turn based',
      icon: Icons.sports_esports,
      isGame: true,
      gameId: 'snakeit',
    ),
    MiniApp(
      id: 'brickit',
      title: 'BrickIt',
      subtitle: 'Brick breaker, turn based',
      icon: Icons.grid_view,
      isGame: true,
      gameId: 'brickit',
    ),
    MiniApp(
      id: 'hexgl',
      title: 'HexGL',
      subtitle: 'Space racing, turn based',
      icon: Icons.flight,
      isGame: true,
      gameId: 'hexgl',
    ),
  ];

  static const MiniApp watchParty = MiniApp(
    id: 'watch',
    title: 'Watch Party',
    subtitle: 'Stream public-domain movies together',
    icon: Icons.movie,
    isGame: false,
  );

    static MiniApp? byId(String id) {
    for (final app in [...games, watchParty]) {
      if (app.id == id) return app;
    }
    return null;
  }
}

/// Message helper: decode a chat message into its mini-app card payload, if any.
MiniAppCardPayload? decodeMiniAppCard(Message message) {
  final game = GameChallengeContent.parse(message.content, message.contentFormat);
  if (game != null) return GameCardPayload.game(game);
  final watch = _watchPartyParse(message);
  if (watch != null) return WatchCardPayload.watch(watch);
  return null;
}

WatchPartyContent? _watchPartyParse(Message message) =>
    WatchPartyContent.parse(message.content, message.contentFormat);

/// Sealed-ish payload describing which kind of mini-app card a message holds.
sealed class MiniAppCardPayload {
  const MiniAppCardPayload();
}

class GameCardPayload extends MiniAppCardPayload {
  const GameCardPayload.game(this.content);
  final GameChallengeContent content;
}

class WatchCardPayload extends MiniAppCardPayload {
  const WatchCardPayload.watch(this.content);
  final WatchPartyContent content;
}
/// Display title for a game id, or null if unknown.
String? gameTitleFor(String gameId) {
  for (final g in MiniApp.games) {
    if (g.gameId == gameId) return g.title;
  }
  return null;
}
