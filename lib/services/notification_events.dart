import 'notification_policy.dart';
import 'supabase.dart';

/// A single row in the user's persistent notification history (Layer 3 center).
///
/// Maps 1:1 to `bro_notification_events`. Contains no message content — the
/// client renders the notification by joining `conversation_id`/`source_id`
/// against in-app data it already reads (encrypted messages).
class NotificationEvent {
  const NotificationEvent({
    required this.id,
    required this.category,
    required this.kind,
    required this.occurredAt,
    this.conversationId,
    this.sourceId,
    this.actorId,
    this.delivered = false,
    this.dismissed = false,
    this.readAt,
  });

  final String id;
  final NotificationCategory category;
  final String kind;
  final DateTime occurredAt;
  final String? conversationId;
  final String? sourceId;
  final String? actorId;
  final bool delivered;
  final bool dismissed;
  final DateTime? readAt;

  bool get isUnread => readAt == null && !dismissed;

  factory NotificationEvent.fromJson(Map<String, dynamic> json) =>
      NotificationEvent(
        id: json['id'] as String,
        category: NotificationCategory.fromApi(json['category'] as String?),
        kind: json['kind'] as String,
        occurredAt: DateTime.parse(json['occurred_at'] as String),
        conversationId: json['conversation_id'] as String?,
        sourceId: json['source_id'] as String?,
        actorId: json['actor_id'] as String?,
        delivered: json['delivered'] as bool? ?? false,
        dismissed: json['dismissed'] as bool? ?? false,
        readAt: json['read_at'] is String
            ? DateTime.tryParse(json['read_at'] as String)
            : null,
      );
}

/// Streams and mutates the user's persistent notification history.
class NotificationEventsService {
  NotificationEventsService._();

  static Future<List<NotificationEvent>> load({
    int limit = 100,
    DateTime? before,
  }) async {
    try {
      final rows = await Supa.client
          .rpc('list_bro_notifications', params: {
        'p_limit': limit,
        if (before != null) 'p_before': before.toUtc().toIso8601String(),
      }).select();
      return (rows as List).cast<Map<String, dynamic>>().map(NotificationEvent.fromJson).toList();
    } catch (_) {
      return const <NotificationEvent>[];
    }
  }

  static Future<void> markRead(String eventId) async {
    try {
      await Supa.client.rpc('read_bro_notification', params: {'p_event_id': eventId});
    } catch (_) {
      // History read state is best-effort; the push still works.
    }
  }

  static Future<void> markAllRead() async {
    try {
      final rows = await Supa.client
          .from('bro_notification_events')
          .update({'read_at': DateTime.now().toUtc().toIso8601String()})
          .eq('read_at', 'null')
          .eq('dismissed', false);
      return rows;
    } catch (_) {
      // no-op
    }
  }

  static Future<void> dismiss(String eventId) async {
    try {
      await Supa.client.rpc('dismiss_bro_notification',
          params: {'p_event_id': eventId});
    } catch (_) {
      // no-op
    }
  }

  /// Records a history event after the client handled a push (or an in-app
  /// foreground notice). Persists even if the transient push delivery has
  /// expired. Returns the new event id.
  static Future<String?> record({
    required NotificationCategory category,
    required String kind,
    String? conversationId,
    String? sourceId,
    String? actorId,
  }) async {
    try {
      final result = await Supa.client.rpc('record_bro_notification', params: {
        'p_category': category.api,
        'p_kind': kind,
        if (conversationId != null) 'p_conversation_id': conversationId,
        if (sourceId != null) 'p_source_id': sourceId,
        if (actorId != null) 'p_actor_id': actorId,
      });
      return result as String?;
    } catch (_) {
      return null;
    }
  }
}
