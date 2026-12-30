import 'dart:async';
import 'dart:developer' as dev;
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/group.dart';
import '../models/group_pulse_models.dart';
import 'avatar_upload.dart';
import 'group_realtime.dart';
import 'supabase.dart';

class Groups {
  static final client = Supabase.instance.client;

  static final Map<String, _GroupCacheEntry> _groupCache = {};
  static const Duration _groupCacheTtl = Duration(seconds: 30);
  static const int _groupCacheMax = 32;

  static void invalidateGroupCache({String? groupId}) {
    if (groupId == null) {
      _groupCache.clear();
    } else {
      _groupCache.remove(groupId);
    }
  }

  static void _cacheGroup(String groupId, ChatGroup? group) {
    if (_groupCache.length >= _groupCacheMax) {
      final oldest = _groupCache.keys.firstOrNull;
      if (oldest != null) _groupCache.remove(oldest);
    }
    _groupCache[groupId] = _GroupCacheEntry(group, DateTime.now());
  }

  static ChatGroup? _cachedGroup(String groupId) {
    final entry = _groupCache[groupId];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.fetchedAt) > _groupCacheTtl) {
      _groupCache.remove(groupId);
      return null;
    }
    return entry.value;
  }

  /// Create a private group. The creator is its owner and its conversation.
  static Future<String> create({
    required String name,
    String? description,
    String? avatarPath,
  }) async {
    final result = await client.rpc('create_group', params: {
      'p_name': name,
      'p_description': description,
      'p_avatar_path': avatarPath,
    });
    invalidateGroupCache();
    return result as String;
  }

  /// Update group details. Omitted values stay unchanged; `null` or an empty
  /// description clears it, and an empty avatarPath clears the avatar.
  static Future<void> updateGroup(
    String groupId, {
    String? name,
    Object? description = _unchanged,
    Object? avatarPath = _unchanged,
    bool? isAnnouncementEnabled,
    GroupNotificationPreference? notificationPreference,
  }) async {
    final params = <String, dynamic>{
      'p_group_id': groupId,
      'p_name': name,
      if (!identical(description, _unchanged))
        'p_description': (description as String?) ?? '',
      if (!identical(avatarPath, _unchanged))
        'p_avatar_path': (avatarPath as String?) ?? '',
      if (isAnnouncementEnabled != null)
        'p_is_announcement_enabled': isAnnouncementEnabled,
      if (notificationPreference != null)
        'p_notification_preference': notificationPreference.value,
    };
    await client.rpc('update_group', params: params);
    invalidateGroupCache(groupId: groupId);
  }

  static Future<void> deleteGroup(String groupId) async {
    await client.rpc('delete_group', params: {'p_group_id': groupId});
    invalidateGroupCache(groupId: groupId);
  }

  static Future<void> leaveGroup(String groupId) async {
    await client.rpc('leave_group', params: {'p_group_id': groupId});
    invalidateGroupCache(groupId: groupId);
  }

  static Future<List<ChatGroup>> getAllGroups() async {
    try {
      final result = await client.rpc('get_my_groups');
      if (result is List) {
        return result
            .map((row) => ChatGroup.fromJson(row as Map<String, dynamic>))
            .toList();
      }
      return [];
    } catch (e) {
      dev.log('getAllGroups failed: $e', error: e);
      rethrow;
    }
  }

  static Future<ChatGroup?> getGroup(String groupId) async {
    final cached = _cachedGroup(groupId);
    if (cached != null) return cached;
    final result =
        await client.rpc('get_group', params: {'p_group_id': groupId});
    final group = result is! List || result.isEmpty
        ? null
        : ChatGroup.fromJson(result.first as Map<String, dynamic>);
    _cacheGroup(groupId, group);
    return group;
  }

  static Future<ChatGroup?> getGroupForConversation(
      String conversationId) async {
    final result = await client.rpc('get_group_for_conversation', params: {
      'p_conversation_id': conversationId,
    });
    if (result is! List || result.isEmpty) return null;
    return ChatGroup.fromJson(result.first as Map<String, dynamic>);
  }

  static Future<List<ChatGroupMember>> getGroupMembers(String groupId) async {
    final result =
        await client.rpc('get_group_members', params: {'p_group_id': groupId});
    if (result is List) {
      final rows = result
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      final enriched = await Supa.attachVisibleAvatarConfigs(
        rows,
        userKey: 'user_id',
        configKey: 'avatar_config',
      );
      return enriched.map(ChatGroupMember.fromJson).toList();
    }
    return [];
  }

  static Future<String> invite(String groupId, String userId) async {
    final result = await client.rpc('invite_to_group', params: {
      'p_group_id': groupId,
      'p_user_id': userId,
    });
    invalidateGroupCache(groupId: groupId);
    return result as String;
  }

  static Future<List<GroupInvite>> pendingInvites() async {
    final result = await client.rpc('group_pending_invites');
    if (result is! List) return const [];
    return result
        .map((row) => GroupInvite.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  static Future<List<GroupPendingInvite>> invitesForGroup(
      String groupId) async {
    final result = await client
        .rpc('group_invites_for_group', params: {'p_group_id': groupId});
    if (result is! List) return const [];
    return result
        .map((row) => GroupPendingInvite.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  static Future<void> acceptInvite(String inviteId) =>
      client.rpc('accept_group_invite', params: {'p_invite_id': inviteId});

  static Future<void> declineInvite(String inviteId) =>
      client.rpc('decline_group_invite', params: {'p_invite_id': inviteId});

  static Future<void> revokeInvite(String inviteId) =>
      client.rpc('revoke_group_invite', params: {'p_invite_id': inviteId});

  static Future<void> removeMember(String groupId, String userId) async {
    await client.rpc('remove_group_member', params: {
      'p_group_id': groupId,
      'p_user_id': userId,
    });
    invalidateGroupCache(groupId: groupId);
  }

  static Future<void> setMemberRole(
      String groupId, String userId, String role) async {
    await client.rpc('set_group_member_role', params: {
      'p_group_id': groupId,
      'p_user_id': userId,
      'p_role': role,
    });
    invalidateGroupCache(groupId: groupId);
  }

  static Future<void> transferOwnership(
      String groupId, String newOwnerId) async {
    await client.rpc('transfer_group_ownership', params: {
      'p_group_id': groupId,
      'p_new_owner_id': newOwnerId,
    });
    invalidateGroupCache(groupId: groupId);
  }

  /// Uploads a group avatar under `groups/<group-id>/` in the public avatars
  /// bucket. Storage RLS allows this only for the group's owner/admins.
  static Future<String> uploadAvatar(String groupId, Uint8List bytes) async {
    if (client.auth.currentUser == null) {
      throw StateError('Sign in to change the group photo.');
    }
    final format = await validateAvatarImage(bytes);
    final objectPath =
        'groups/$groupId/avatar-${const Uuid().v4()}.${format.extension}';
    await client.storage.from('avatars').uploadBinary(
          objectPath,
          bytes,
          fileOptions: FileOptions(
            cacheControl: '3600',
            contentType: format.contentType,
          ),
        );
    return objectPath;
  }

  static Future<void> deleteAvatar(String objectPath) async {
    try {
      await client.storage.from('avatars').remove([objectPath]);
    } catch (_) {
      // Cleanup is best effort and must not hide a successful group update.
    }
  }

  static String? avatarUrl(String? objectPath) {
    final path = objectPath?.trim();
    if (path == null || path.isEmpty) return null;
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return path;
    }
    return client.storage.from('avatars').getPublicUrl(path);
  }

  /// Watch for group changes (realtime + polling fallback)
  static Stream<List<ChatGroup>> watchMyGroups() => _watch<List<ChatGroup>>(
        'bro-groups:${client.auth.currentUser?.id ?? 'anon'}',
        getAllGroups,
        tables: const ['groups', 'group_members', 'group_conversations'],
      );

  static Stream<List<GroupInvite>> watchPendingInvites() =>
      _watch<List<GroupInvite>>(
        'bro-group-invites:${client.auth.currentUser?.id ?? 'anon'}',
        pendingInvites,
        tables: const ['group_invites'],
      );

  static Stream<void> watchGroupChanges(String groupId) => _watch<void>(
        'bro-group-detail:$groupId',
        () async => invalidateGroupCache(groupId: groupId),
        tables: const ['groups', 'group_members', 'group_invites'],
        emitInitial: false,
      );

  /// Watch for group announcements
  static Stream<List<GroupAnnouncement>> watchGroupAnnouncements(
      String groupId) => _watch<List<GroupAnnouncement>>(
        'bro-group-announcements:$groupId',
        () async => fetchGroupAnnouncements(groupId),
        tables: const ['group_announcements'],
      );

  /// Watch for group events
  static Stream<List<GroupEvent>> watchGroupEvents(String groupId) =>
      _watch<List<GroupEvent>>(
        'bro-group-events:$groupId',
        () async => fetchGroupEvents(groupId),
        tables: const ['group_events'],
      );

  /// Watch for group topics
  static Stream<List<GroupTopic>> watchGroupTopics(String groupId) =>
      _watch<List<GroupTopic>>(
        'bro-group-topics:$groupId',
        () async => fetchGroupTopics(groupId),
        tables: const ['group_topics'],
      );

  /// Watch for group media
  static Stream<List<GroupMedia>> watchGroupMedia(String groupId) =>
      _watch<List<GroupMedia>>(
        'bro-group-media:$groupId',
        () async => fetchGroupMedia(groupId),
        tables: const ['group_media'],
      );

  /// Fetch group announcements from DB
  static Future<List<GroupAnnouncement>> fetchGroupAnnouncements(
      String groupId) async {
    final result = await client.rpc('get_group_announcements', params: {
      'p_group_id': groupId,
    });
    if (result is! List) return const [];
    return result
        .map((row) => GroupAnnouncement.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  /// Fetch group events from DB
  static Future<List<GroupEvent>> fetchGroupEvents(String groupId) async {
    final result = await client.rpc('get_group_events', params: {
      'p_group_id': groupId,
    });
    if (result is! List) return const [];
    return result
        .map((row) => GroupEvent.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  /// Fetch group topics from DB
  static Future<List<GroupTopic>> fetchGroupTopics(String groupId) async {
    final result = await client.rpc('get_group_topics', params: {
      'p_group_id': groupId,
    });
    if (result is! List) return const [];
    return result
        .map((row) => GroupTopic.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  /// Fetch group media from DB
  static Future<List<GroupMedia>> fetchGroupMedia(String groupId) async {
    final result = await client.rpc('get_group_media', params: {
      'p_group_id': groupId,
    });
    if (result is! List) return const [];
    return result
        .map((row) => GroupMedia.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  /// Create a group announcement
  static Future<String> createAnnouncement({
    required String groupId,
    required String title,
    required String content,
    String? mediaPath,
    String? mediaType,
  }) async {
    final result = await client.rpc('create_group_announcement', params: {
      'p_group_id': groupId,
      'p_title': title,
      'p_content': content,
      'p_media_path': mediaPath,
      'p_media_type': mediaType,
    });
    return result as String;
  }

  /// Acknowledge an announcement
  static Future<void> acknowledgeAnnouncement(
      String groupId, String announcementId) async {
    await client.rpc('acknowledge_group_announcement', params: {
      'p_group_id': groupId,
      'p_announcement_id': announcementId,
    });
  }

  /// Create a group event
  static Future<String> createGroupEvent({
    required String groupId,
    required String title,
    required String description,
    required DateTime startDateTime,
    required DateTime endDateTime,
    String? timezone,
    String? location,
    String? onlineMeetingUrl,
    required String creatorId,
    bool plusOneSupport = false,
    int? attendanceLimit,
  }) async {
    final result = await client.rpc('create_group_event', params: {
      'p_group_id': groupId,
      'p_title': title,
      'p_description': description,
      'p_start_date_time': startDateTime.toIso8601String(),
      'p_end_date_time': endDateTime.toIso8601String(),
      'p_timezone': timezone,
      'p_location': location,
      'p_online_meeting_url': onlineMeetingUrl,
      'p_creator_id': creatorId,
      'p_plus_one_support': plusOneSupport,
      'p_attendance_limit': attendanceLimit,
    });
    return result as String;
  }

  /// Set event RSVP
  static Future<void> setEventRsvp(
      String groupId, String eventId, RSVPState rsvpState) async {
    await client.rpc('set_event_rsvp', params: {
      'p_group_id': groupId,
      'p_event_id': eventId,
      'p_rsvp_state': rsvpState.value,
    });
  }

  /// Create a group topic
  static Future<String> createGroupTopic({
    required String groupId,
    required String name,
    String? description,
    String? icon,
  }) async {
    final result = await client.rpc('create_group_topic', params: {
      'p_group_id': groupId,
      'p_name': name,
      'p_description': description,
      'p_icon': icon,
    });
    return result as String;
  }

  /// Generic realtime watcher: subscribes to Postgres change channels and
  /// emits the refreshed value (debounced), with an optional initial fetch.
  /// Returns an inert stream when signed out.
  static Stream<T> _watch<T>(
    String channelKey,
    Future<T> Function() fetch, {
    required List<String> tables,
    bool emitInitial = true,
  }) {
    final uid = client.auth.currentUser?.id;
    if (uid == null) return Stream<T>.empty();

    final controller = StreamController<T>.broadcast();
    final debouncer = GroupRealtime();
    final channels = <RealtimeChannel>[];
    var listeners = 0;

    Future<void> refresh() async {
      if (controller.isClosed) return;
      try {
        final value = await fetch();
        if (!controller.isClosed) controller.add(value);
      } catch (e) {
        if (!controller.isClosed) controller.addError(e);
      }
    }

    void schedule() => debouncer.schedule(() => unawaited(refresh()));

    controller.onListen = () {
      listeners++;
      if (listeners == 1) {
        if (emitInitial) unawaited(refresh());
        for (final table in tables) {
          try {
            final channel = client
                .channel('$channelKey-$table')
                .onPostgresChanges(
                  event: PostgresChangeEvent.all,
                  schema: 'public',
                  table: table,
                  callback: (_) => schedule(),
                )
                .subscribe();
            channels.add(channel);
          } catch (_) {
            // Realtime unavailable: initial fetch still delivers data.
          }
        }
      }
    };

    controller.onCancel = () {
      listeners--;
      if (listeners == 0) {
        for (final channel in channels) {
          unawaited(channel.unsubscribe());
        }
        channels.clear();
        debouncer.cancel();
      }
    };

    return controller.stream;
  }
}

const Object _unchanged = Object();

class _GroupCacheEntry {
  const _GroupCacheEntry(this.value, this.fetchedAt);

  final ChatGroup? value;
  final DateTime fetchedAt;
}