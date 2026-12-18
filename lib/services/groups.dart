import 'dart:async';
import 'dart:developer' as dev;
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/group.dart';
import 'avatar_upload.dart';
import 'group_realtime.dart';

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
  }) async {
    final params = <String, dynamic>{
      'p_group_id': groupId,
      'p_name': name,
      if (!identical(description, _unchanged))
        'p_description': (description as String?) ?? '',
      if (!identical(avatarPath, _unchanged))
        'p_avatar_path': (avatarPath as String?) ?? '',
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
      return result
          .map((row) => ChatGroupMember.fromJson(row as Map<String, dynamic>))
          .toList();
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

  static Stream<T> _watch<T>(
    String topic,
    Future<T> Function() fetch, {
    required List<String> tables,
    bool emitInitial = true,
  }) {
    final controller = StreamController<T>.broadcast();
    final debouncer = GroupRealtime();
    StreamSubscription<void>? poll;
    RealtimeChannel? channel;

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
      if (emitInitial) unawaited(refresh());
      final uid = client.auth.currentUser?.id;
      if (uid != null) {
        try {
          RealtimeChannel built = client.channel(topic);
          for (final table in tables) {
            built = built.onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: table,
              callback: (_) => schedule(),
            );
          }
          channel = built..subscribe();
        } catch (e) {
          dev.log('Group realtime setup failed: $e', error: e);
        }
      }
      poll = Stream<void>.periodic(const Duration(seconds: 60))
          .listen((_) => unawaited(refresh()));
    };

    controller.onCancel = () {
      debouncer.cancel();
      poll?.cancel();
      final active = channel;
      channel = null;
      if (active != null) unawaited(client.removeChannel(active));
    };
    return controller.stream;
  }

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
}

const Object _unchanged = Object();

class _GroupCacheEntry {
  const _GroupCacheEntry(this.value, this.fetchedAt);

  final ChatGroup? value;
  final DateTime fetchedAt;
}
