import 'package:supabase_flutter/supabase_flutter.dart';

/// A message that will be delivered at a future time.
class ScheduledMessage {
  final String id;
  final String senderId;
  final String conversationId;
  final String content;
  final String? attachmentUrl;
  final String? attachmentMime;
  final String? replyToId;
  final DateTime scheduledAt;
  final DateTime createdAt;

  ScheduledMessage({
    required this.id,
    required this.senderId,
    required this.conversationId,
    required this.content,
    this.attachmentUrl,
    this.attachmentMime,
    this.replyToId,
    required this.scheduledAt,
    required this.createdAt,
  });

  factory ScheduledMessage.fromJson(Map<String, dynamic> json) =>
      ScheduledMessage(
        id: json['id'] as String,
        senderId: json['sender_id'] as String,
        conversationId: json['conversation_id'] as String,
        content: json['content'] as String,
        attachmentUrl: json['attachment_url'] as String?,
        attachmentMime: json['attachment_mime'] as String?,
        replyToId: json['reply_to_id'] as String?,
        scheduledAt: json['scheduled_at'] is DateTime
            ? json['scheduled_at'] as DateTime
            : DateTime.parse(json['scheduled_at'] as String),
        createdAt: json['created_at'] is DateTime
            ? json['created_at'] as DateTime
            : DateTime.parse(json['created_at'] as String),
      );
}

class ScheduledMessages {
  ScheduledMessages._();

  static SupabaseClient get _client => Supabase.instance.client;

  /// Insert a message that will be delivered by the server dispatcher at
  /// [scheduledAt].
  static Future<ScheduledMessage> schedule({
    required String conversationId,
    required String content,
    required DateTime scheduledAt,
    String? replyToId,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Not authenticated');

    final trimmed = content.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Type a message first.');
    }
    if (trimmed.length > 4000) {
      throw ArgumentError(
          'Scheduled messages must be 4000 characters or less.');
    }
    if (!scheduledAt.isAfter(DateTime.now())) {
      throw ArgumentError('Pick a time in the future.');
    }

    final res = await _client
        .from('scheduled_messages')
        .insert({
          'sender_id': user.id,
          'conversation_id': conversationId,
          'content': trimmed,
          if (replyToId != null) 'reply_to_id': replyToId,
          'scheduled_at': scheduledAt.toUtc().toIso8601String(),
        })
        .select()
        .single();

    return ScheduledMessage.fromJson(res);
  }

  /// Fetch all scheduled messages for the current user.
  static Future<List<ScheduledMessage>> list() async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Not authenticated');
    final res = await _client
        .from('scheduled_messages')
        .select()
        .eq('sender_id', user.id)
        .order('scheduled_at', ascending: true);
    return (res as List).map((e) => ScheduledMessage.fromJson(e)).toList();
  }

  /// Cancel (delete) one of the current user's scheduled messages.
  static Future<void> cancel(String id) async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Not authenticated');
    await _client
        .from('scheduled_messages')
        .delete()
        .eq('id', id)
        .eq('sender_id', user.id);
  }
}
