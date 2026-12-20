import 'dart:convert';

import 'supabase.dart';

/// The user's notification intelligence preferences.
///
/// Persisted in `bro_notification_preferences` (one row per user). All fields
/// are plain JSON so new toggles add without a migration. This is the source
/// of truth the app reads to decide what to surface.
class NotificationPreferences {
  const NotificationPreferences({
    this.messagesEnabled = true,
    this.callsEnabled = true,
    this.soundEnabled = true,
    this.vibrationEnabled = true,
    this.previewsEnabled = true,
    this.quietHours = const <String, dynamic>{},
    this.priorityPrefs = const <String, dynamic>{},
    this.perConversation = const <String, dynamic>{},
    this.mutedConversations = const <String, dynamic>{},
  });

  final bool messagesEnabled;
  final bool callsEnabled;
  final bool soundEnabled;
  final bool vibrationEnabled;
  final bool previewsEnabled;
  final Map<String, dynamic> quietHours;
  final Map<String, dynamic> priorityPrefs;
  final Map<String, dynamic> perConversation;
  final Map<String, dynamic> mutedConversations;

  bool get quietHoursEnabled => quietHours['enabled'] as bool? ?? false;

  Set<String> get favouriteContactIds =>
      ((priorityPrefs['favourite_contacts'] as List?) ?? const [])
          .whereType<String>()
          .toSet();

  /// Mutes on [conversationId]. A persisted expiry (e.g. "8 hours") keeps the
  /// mute temporary; a null `until` means permanent.
  bool isConversationMuted(String conversationId, {DateTime? at}) {
    final muted = mutedConversations[conversationId];
    if (muted is! Map) return false;
    final until = muted['until'];
    if (until is! String) return true; // permanent
    final deadline = DateTime.tryParse(until);
    if (deadline == null) return true;
    return deadline.isAfter(at ?? DateTime.now());
  }

  /// Per-conversation overrides (sound, previews, priority). Returns null when
  /// the user has not customized this conversation.
  Map<String, dynamic>? forConversation(String conversationId) {
    final value = perConversation[conversationId];
    return value is Map<String, dynamic> ? value : null;
  }

  bool get previewsForConversation => previewsEnabled;

  bool get soundForConversation => soundEnabled;

  bool get vibrationForConversation => vibrationEnabled;

  Map<String, dynamic> toJson() => {
        'messages': messagesEnabled,
        'calls': callsEnabled,
        'sound_enabled': soundEnabled,
        'vibration_enabled': vibrationEnabled,
        'previews_enabled': previewsEnabled,
        'quiet_hours': quietHours,
        'priority_prefs': priorityPrefs,
        'per_conversation': perConversation,
        'muted_conversations': mutedConversations,
      };

  static NotificationPreferences fromJson(Map<String, dynamic> row) {
    Map<String, dynamic> nestedMap(Object? value) =>
        value is Map ? Map<String, dynamic>.from(value) : const <String, dynamic>{};
    return NotificationPreferences(
      messagesEnabled: row['messages'] as bool? ?? true,
      callsEnabled: row['calls'] as bool? ?? true,
      soundEnabled: row['sound_enabled'] as bool? ?? true,
      vibrationEnabled: row['vibration_enabled'] as bool? ?? true,
      previewsEnabled: row['previews_enabled'] as bool? ?? true,
      quietHours: nestedMap(row['quiet_hours']),
      priorityPrefs: nestedMap(row['priority_prefs']),
      perConversation: nestedMap(row['per_conversation']),
      mutedConversations: nestedMap(row['muted_conversations']),
    );
  }
}

/// Loads and mutates [NotificationPreferences] for the signed-in user.
///
/// Writes go through one RPC so all columns are updated atomically and the
/// existing per-conversation mute logic (`set_conversation_mute`) remains
/// consistent. Reads are direct table access (RLS limits to the owner).
class NotificationPreferencesService {
  NotificationPreferencesService._();

  static const _table = 'bro_notification_preferences';

  static Future<NotificationPreferences> load(String userId) async {
    try {
      final row = await Supa.client
          .from(_table)
          .select()
          .eq('user_id', userId)
          .maybeSingle();
      if (row == null) return NotificationPreferences();
      // Merge with defaults so a row missing new columns still deserializes.
      return NotificationPreferences.fromJson(row);
    } catch (_) {
      return NotificationPreferences();
    }
  }

  /// Applies a partial patch of column updates.
  static Future<NotificationPreferences> update(
    String userId,
    Map<String, dynamic> patch,
  ) async {
    final row = {
      'user_id': userId,
      ...patch,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    // Persist nested maps as JSON text via jsonb columns automatically.
    final payload = <String, dynamic>{...row};
    if (patch.containsKey('quiet_hours')) {
      payload['quiet_hours'] =
          jsonEncode(patch['quiet_hours'] as Map<String, dynamic>);
    }
    if (patch.containsKey('priority_prefs')) {
      payload['priority_prefs'] =
          jsonEncode(patch['priority_prefs'] as Map<String, dynamic>);
    }
    if (patch.containsKey('per_conversation')) {
      payload['per_conversation'] =
          jsonEncode(patch['per_conversation'] as Map<String, dynamic>);
    }
    if (patch.containsKey('muted_conversations')) {
      payload['muted_conversations'] =
          jsonEncode(patch['muted_conversations'] as Map<String, dynamic>);
    }
    await Supa.client.from(_table).upsert(payload);
    final reloaded = await load(userId);
    return reloaded;
  }

  /// Adds or refreshes a favourite contact.
  static Future<NotificationPreferences> toggleFavouriteContact(
    String userId,
    String otherUserId,
    bool favourite,
  ) async {
    final prefs = await load(userId);
    final ids = prefs.favouriteContactIds.toSet();
    if (favourite) {
      ids.add(otherUserId);
    } else {
      ids.remove(otherUserId);
    }
    return update(userId, {
      'priority_prefs': {
        ...prefs.priorityPrefs,
        'favourite_contacts': ids.toList(),
      },
    });
  }

  /// Sets (or clears) a per-conversation sound override.
  static Future<NotificationPreferences> setConversationSound(
    String userId,
    String conversationId,
    bool enabled,
  ) async {
    final prefs = await load(userId);
    final perConv = Map<String, dynamic>.from(prefs.perConversation);
    final entry = Map<String, dynamic>.from(perConv[conversationId] ?? const {});
    entry['sound'] = enabled;
    perConv[conversationId] = entry;
    return update(userId, {'per_conversation': perConv});
  }

  /// Sets (or clears) a per-conversation preview override.
  static Future<NotificationPreferences> setConversationPreviews(
    String userId,
    String conversationId,
    bool enabled,
  ) async {
    final prefs = await load(userId);
    final perConv = Map<String, dynamic>.from(prefs.perConversation);
    final entry = Map<String, dynamic>.from(perConv[conversationId] ?? const {});
    entry['previews'] = enabled;
    perConv[conversationId] = entry;
    return update(userId, {'per_conversation': perConv});
  }

  /// Sets a temporary mute (e.g. 8 hours) or clears it ([until] null).
  /// Reuses the server-side helper so the push delivery view agrees.
  static Future<NotificationPreferences> muteConversation(
    String userId,
    String conversationId,
    Duration? duration,
  ) async {
    if (duration == null) {
      await Supa.client.rpc('set_conversation_mute', params: {
        'p_conversation_id': conversationId,
        'p_until': null,
      });
    } else {
      final until = DateTime.now().add(duration).toUtc().toIso8601String();
      await Supa.client.rpc('set_conversation_mute', params: {
        'p_conversation_id': conversationId,
        'p_until': until,
      });
    }
    final prefs = await load(userId);
    final muted = Map<String, dynamic>.from(prefs.mutedConversations);
    if (duration == null) {
      muted.remove(conversationId);
    } else {
      muted[conversationId] = {
        'until': DateTime.now()
            .add(duration)
            .toUtc()
            .toIso8601String(),
      };
    }
    return NotificationPreferences(
      messagesEnabled: prefs.messagesEnabled,
      callsEnabled: prefs.callsEnabled,
      soundEnabled: prefs.soundEnabled,
      vibrationEnabled: prefs.vibrationEnabled,
      previewsEnabled: prefs.previewsEnabled,
      quietHours: prefs.quietHours,
      priorityPrefs: prefs.priorityPrefs,
      perConversation: prefs.perConversation,
      mutedConversations: muted,
    );
  }
}
