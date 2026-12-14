// Status reactions service.
// NOTE: The backend table 'status_reactions' does not exist yet.
// This file provides the client-side interface; calls will fail until the
// migration is applied. See GitHub issue #174.

import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/supabase.dart';

/// Reaction emoji options for status posts.
const List<String> kStatusReactionEmojis = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

/// Represents a reaction on a status.
class StatusReaction {
  StatusReaction({
    required this.statusId,
    required this.userId,
    required this.emoji,
    required this.createdAt,
  });

  final String statusId;
  final String userId;
  final String emoji;
  final DateTime createdAt;

  factory StatusReaction.fromJson(Map<String, dynamic> json) => StatusReaction(
        statusId: json['status_id'] as String,
        userId: json['user_id'] as String,
        emoji: json['emoji'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
      );
}

/// Service for status reactions.
class StatusReactionsService {
  static SupabaseClient get _client => Supa.client;

  /// Add or update a reaction on a status.
  /// Idempotent via ON CONFLICT on (status_id, user_id).
  static Future<void> upsertReaction({
    required String statusId,
    required String emoji,
  }) async {
    final me = Supa.currentUser;
    if (me == null) throw StateError('Not authenticated');
    if (!kStatusReactionEmojis.contains(emoji)) {
      throw ArgumentError('Invalid reaction emoji');
    }
    await _client.from('status_reactions').upsert({
      'status_id': statusId,
      'user_id': me.id,
      'emoji': emoji,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'status_id,user_id');
  }

  /// Remove the current user's reaction from a status.
  static Future<void> removeReaction(String statusId) async {
    final me = Supa.currentUser;
    if (me == null) return;
    await _client
        .from('status_reactions')
        .delete()
        .eq('status_id', statusId)
        .eq('user_id', me.id);
  }

  /// Fetch all reactions for a status, grouped by emoji with counts.
  static Future<Map<String, List<StatusReaction>>> getReactionsGrouped(
      String statusId) async {
    try {
      final rows = await _client
          .from('status_reactions')
          .select()
          .eq('status_id', statusId)
          .order('created_at');
      final reactions = (rows as List)
          .map((r) => StatusReaction.fromJson(r as Map<String, dynamic>))
          .toList();
      final grouped = <String, List<StatusReaction>>{};
      for (final r in reactions) {
        grouped.putIfAbsent(r.emoji, () => []).add(r);
      }
      return grouped;
    } catch (_) {
      return <String, List<StatusReaction>>{};
    }
  }

  /// Fetch the current user's reaction on a status, if any.
  static Future<String?> getMyReaction(String statusId) async {
    final me = Supa.currentUser;
    if (me == null) return null;
    try {
      final row = await _client
          .from('status_reactions')
          .select('emoji')
          .eq('status_id', statusId)
          .eq('user_id', me.id)
          .maybeSingle();
      return row?['emoji'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// Stream of reactions for a status (realtime).
  static Stream<Map<String, List<StatusReaction>>> watchReactions(
      String statusId) {
    return _client
        .from('status_reactions')
        .stream(primaryKey: ['id'])
        .eq('status_id', statusId)
        .asyncMap((rows) {
      final reactions = (rows as List)
          .map((r) => StatusReaction.fromJson(r as Map<String, dynamic>))
          .toList();
      final grouped = <String, List<StatusReaction>>{};
      for (final r in reactions) {
        grouped.putIfAbsent(r.emoji, () => []).add(r);
      }
      return grouped;
    });
  }
}
