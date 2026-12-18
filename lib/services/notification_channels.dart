import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/profile.dart';

/// Manages local notification channels and handles foreground/background taps.
/// Initialized once on app start; creates per-conversation Android channels
/// so FCM payloads with dynamic channel IDs are accepted.
class NotificationChannels {
  NotificationChannels._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static final _channelCache = <String, AndroidNotificationChannel>{};
  static bool _initialized = false;
  static void Function(String conversationId, String? action)? _onAction;

  /// Call once during app startup (after Supabase init).
  static Future<void> initialize({
    required void Function(String conversationId, String? action) onAction,
  }) async {
    if (_initialized) return;
    _onAction = onAction;

    // Platform-specific init
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosInit = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const initSettings = InitializationSettings(
      android: androidInit,
      iOS: iosInit,
      macOS: iosInit,
    );

    await _plugin.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: _handleResponse,
      onDidReceiveBackgroundNotificationResponse: _handleResponse,
    );

    // Create default channels
    await _createDefaultChannels();
    _initialized = true;
  }

  static void _handleResponse(NotificationResponse response) {
    final payload = response.payload;
    if (payload == null) return;
    final action = response.actionId; // 'reply' | 'mark_read' | null
    final conversationId = _extractConversationId(payload);
    if (conversationId != null && _onAction != null) {
      _onAction!(conversationId, action);
    }
  }

  static String? _extractConversationId(String payload) {
    try {
      final uri = Uri.parse('bro://notification?$payload');
      return uri.queryParameters['conversation_id'];
    } catch (_) {
      return null;
    }
  }

  /// Create channels that don't vary per conversation.
  static Future<void> _createDefaultChannels() async {
    const calls = AndroidNotificationChannel(
      'bro_calls',
      'Incoming Calls',
      description: 'High-priority call notifications (ringing, missed)',
      importance: Importance.max,
      bypassDnd: true,
      playSound: true,
      enableVibration: true,
      showBadge: false,
    );
    const messages = AndroidNotificationChannel(
      'bro_messages',
      'Messages',
      description: 'Standard message and reminder notifications',
      importance: Importance.defaultImportance,
      playSound: true,
      enableVibration: true,
      showBadge: true,
    );
    await _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(calls);
    await _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(messages);
  }

  static bool _groupCreated = false;

  /// Ensures the 'Conversations' channel group exists before any
  /// per-conversation channel references it. Idempotent.
  static Future<void> _ensureGroup() async {
    if (_groupCreated) return;
    await _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannelGroup(const AndroidNotificationChannelGroup(
            'bro_conversations', 'Conversations'));
    _groupCreated = true;
  }

  /// Ensures a per-conversation channel exists.
  /// Safe to call multiple times — idempotent after first success.
  static Future<void> ensureConversationChannel(String conversationId,
      {String? name, bool isGroup = false}) async {
    if (!_initialized) return;
    if (_channelCache.containsKey(conversationId)) return;

    await _ensureGroup();
    final channelId = 'bro_conv_$conversationId';
    final displayName = name ??
        (isGroup
            ? 'Group Chat'
            : 'Direct Message');
    final channel = AndroidNotificationChannel(
      channelId,
      displayName,
      description: isGroup
          ? 'Notifications for this group'
          : 'Notifications for this conversation',
      importance: Importance.defaultImportance,
      playSound: true,
      enableVibration: true,
      showBadge: true,
      groupId: 'bro_conversations',
    );
    _channelCache[conversationId] = channel;
    await _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);
  }

  /// Call when conversation list is loaded/refreshed to pre-create channels.
  static Future<void> precreateChannels(List<Conversation> conversations) async {
    if (!_initialized) return;
    await Future.wait([
      for (final c in conversations)
        ensureConversationChannel(
          c.id,
          name: c.isGroup ? c.groupName : c.peerDisplayName,
          isGroup: c.isGroup,
        ),
    ]);
  }

  /// Update channel name if conversation title changes.
  static Future<void> updateChannelName(
      String conversationId, String newName) async {
    if (!_initialized) return;
    final existing = _channelCache[conversationId];
    if (existing == null) return;
    final updated = AndroidNotificationChannel(
      existing.id,
      newName,
      description: existing.description,
      groupId: existing.groupId,
      importance: existing.importance,
      bypassDnd: existing.bypassDnd,
      playSound: existing.playSound,
      sound: existing.sound,
      enableVibration: existing.enableVibration,
      vibrationPattern: existing.vibrationPattern,
      showBadge: existing.showBadge,
      enableLights: existing.enableLights,
      ledColor: existing.ledColor,
      audioAttributesUsage: existing.audioAttributesUsage,
    );
    _channelCache[conversationId] = updated;
    await _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(updated);
  }

  /// Delete channel (e.g., when user leaves/deletes conversation).
  static Future<void> deleteChannel(String conversationId) async {
    if (!_initialized) return;
    final channelId = 'bro_conv_$conversationId';
    await _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.deleteNotificationChannel(channelId: channelId);
    _channelCache.remove(conversationId);
  }

  /// Show a local notification (used for testing/foreground fallback).
  static Future<void> showLocal({
    required String conversationId,
    required String title,
    required String body,
    String? payload,
    int id = 0,
    bool isCall = false,
  }) async {
    if (!_initialized) return;
    final channelId = isCall ? 'bro_calls' : 'bro_conv_$conversationId';
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          isCall ? 'Incoming Calls' : 'Conversation',
          importance: isCall ? Importance.max : Importance.defaultImportance,
          priority: isCall ? Priority.max : Priority.defaultPriority,
          tag: 'bro_$conversationId',
          groupKey: isCall ? 'bro_calls' : conversationId,
          actions: const [
            AndroidNotificationAction('reply', 'Reply',
                allowGeneratedReplies: true),
            AndroidNotificationAction('mark_read', 'Mark read'),
          ],
        ),
        iOS: const DarwinNotificationDetails(
          threadIdentifier: 'bro_conv',
        ),
      ),
      payload: payload,
    );
  }

  static bool get initialized => _initialized;
}
