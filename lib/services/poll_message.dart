import 'dart:convert';

import '../models/profile.dart';

/// Decodes the complete poll snapshot stored on a poll message. Older
/// `poll_v1` rows contain only a partial snapshot and are returned as null so
/// the UI can load the authoritative poll by message id instead of crashing.
Poll? parsePollMessageSnapshot(
  String content, {
  String? messageId,
  String? conversationId,
}) {
  try {
    final decoded = jsonDecode(content);
    if (decoded is! Map) return null;
    final snapshot = Map<String, dynamic>.from(decoded);
    for (final key in const [
      'id',
      'message_id',
      'conversation_id',
      'creator_id',
      'question',
    ]) {
      final value = snapshot[key];
      if (value is! String || value.trim().isEmpty) return null;
    }
    // Older poll_v1 rows have only the question/type. A missing or partial
    // options list must trigger the authoritative lookup, not an empty card.
    if (snapshot['options'] is! List) return null;
    final poll = Poll.fromJson(snapshot);
    if (messageId != null && poll.messageId != messageId) return null;
    if (conversationId != null && poll.conversationId != conversationId) {
      return null;
    }
    return poll.options.length >= 2 ? poll : null;
  } catch (_) {
    return null;
  }
}
