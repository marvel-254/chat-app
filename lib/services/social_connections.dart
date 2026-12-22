// Social relationship service.
//
// Small, focused seam for mutual connections, shared groups and follow state.
// Kept separate from the large Supa facade so the calculations and UI labels
// can be unit-tested without a backend. All reads are caller-scoped on the
// server (auth.uid()); no service-role credentials are used here.

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/profile.dart';

/// The relationship the current user has with another account.
enum FollowState {
  unknown,
  none,
  following,
  requested;

  /// Parses the authoritative value returned by `set_social_follow`.
  static FollowState parse(Object? value) => switch (value?.toString()) {
        'following' => FollowState.following,
        'requested' => FollowState.requested,
        'none' => FollowState.none,
        _ => FollowState.unknown,
      };

  bool get isFollowing => this == FollowState.following;
  bool get isRequested => this == FollowState.requested;
  bool get isEmpty => this == FollowState.none;
}

/// Relationship state for one user plus whether that user follows the owner
/// of the list being viewed (the "follow back" signal).
class FollowStateInfo {
  const FollowStateInfo({
    required this.state,
    required this.followsOwner,
  });

  final FollowState state;
  final bool followsOwner;

  static FollowStateInfo fromJson(Map<String, dynamic> json) => FollowStateInfo(
        state: json['is_following'] == true
            ? FollowState.following
            : (json['is_requested'] == true
                ? FollowState.requested
                : FollowState.none),
        followsOwner: json['follows_owner'] == true,
      );
}

/// Label shown on the primary action button for a relationship.
String followButtonLabel(FollowState state, {bool followsYou = false}) =>
    switch (state) {
      FollowState.following => 'Following',
      FollowState.requested => 'Requested',
      _ => followsYou ? 'Follow back' : 'Follow',
    };

/// Short contextual badge shown next to a person in social lists.
/// Returns null when no badge is warranted.
String? relationshipBadge({
  required FollowState state,
  required bool followsOwner,
}) {
  if (state.isFollowing && followsOwner) return 'Mutual';
  if (followsOwner) return 'Follows you';
  if (state.isRequested) return 'Requested';
  return null;
}

/// Compact, locale-independent count formatting shared by social surfaces.
String formatSocialCount(int count) {
  if (count < 0) return '—';
  if (count >= 1000000) {
    return '${(count / 1000000).toStringAsFixed(1)}M';
  }
  if (count >= 1000) return '${(count / 1000).toStringAsFixed(1)}K';
  return '$count';
}

/// A person both the viewer and the profile owner follow.
class MutualConnection {
  const MutualConnection({
    required this.profile,
    required this.isFollower,
    required this.isFollowing,
  });

  final Profile profile;
  final bool isFollower;
  final bool isFollowing;

  factory MutualConnection.fromJson(Map<String, dynamic> json) =>
      MutualConnection(
        profile: Profile.fromJson(json),
        isFollower: json['is_follower'] == true,
        isFollowing: json['is_following'] == true,
      );

  String? get badge => relationshipBadge(
        state: isFollowing ? FollowState.following : FollowState.none,
        followsOwner: isFollower,
      );
}

/// A group both the viewer and the profile owner are members of.
///
/// The server only returns groups the viewer already belongs to, so every
/// field here is already visible to the viewer through the normal group API.
class SharedGroup {
  const SharedGroup({
    required this.id,
    required this.name,
    this.description,
    this.avatarPath,
    this.memberCount = 0,
    this.myRole = 'member',
    this.conversationId,
  });

  final String id;
  final String name;
  final String? description;
  final String? avatarPath;
  final int memberCount;
  final String myRole;
  final String? conversationId;

  factory SharedGroup.fromJson(Map<String, dynamic> json) => SharedGroup(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Group',
        description: json['description'] as String?,
        avatarPath: json['avatar_path'] as String?,
        memberCount: (json['member_count'] as num?)?.toInt() ?? 0,
        myRole: json['my_role'] as String? ?? 'member',
        conversationId: json['conversation_id'] as String?,
      );

  String get memberCountLabel => switch (memberCount) {
        0 => 'Group',
        1 => '1 member',
        _ => '$memberCount members',
      };
}

class SocialConnections {
  SocialConnections._();

  static final SupabaseClient client = Supabase.instance.client;

  /// Server-authoritative follow/unfollow. The RPC reads the target's privacy
  /// setting and block list, and returns the resulting state in one round trip.
  static Future<FollowState> setFollow(String targetId, bool follow) async {
    final result = await client.rpc('set_social_follow', params: {
      'p_target_id': targetId,
      'p_follow': follow,
    });
    return FollowState.parse(result);
  }

  /// One batched lookup for a whole page instead of one query per row.
  static Future<Map<String, FollowStateInfo>> getFollowStates(
    String ownerId,
    List<String> userIds,
  ) async {
    if (userIds.isEmpty) return <String, FollowStateInfo>{};
    try {
      final rows = await client.rpc('get_connection_follow_states', params: {
        'p_owner_id': ownerId,
        'p_user_ids': userIds.take(100).toList(),
      });
      return {
        for (final row in (rows as List).cast<Map<String, dynamic>>())
          row['user_id'] as String: FollowStateInfo.fromJson(row),
      };
    } catch (_) {
      // Relationship state is supplementary; lists remain usable offline.
      return <String, FollowStateInfo>{};
    }
  }

  static Future<List<MutualConnection>> getMutualConnections(
    String userId, {
    int limit = 12,
    int offset = 0,
  }) async {
    final rows = await client.rpc('get_mutual_connections', params: {
      'p_user_id': userId,
      'p_limit': limit.clamp(1, 100),
      'p_offset': offset.clamp(0, 100000),
    });
    return (rows as List)
        .cast<Map<String, dynamic>>()
        .map(MutualConnection.fromJson)
        .toList();
  }

  static Future<int> countMutualConnections(String userId) async {
    final result = await client.rpc('count_mutual_connections', params: {
      'p_user_id': userId,
    });
    return (result as num?)?.toInt() ?? 0;
  }

  static Future<List<SharedGroup>> getSharedGroups(
    String userId, {
    int limit = 6,
    int offset = 0,
  }) async {
    final rows = await client.rpc('get_shared_groups', params: {
      'p_user_id': userId,
      'p_limit': limit.clamp(1, 100),
      'p_offset': offset.clamp(0, 100000),
    });
    return (rows as List)
        .cast<Map<String, dynamic>>()
        .map(SharedGroup.fromJson)
        .toList();
  }

  static Future<int> countSharedGroups(String userId) async {
    final result = await client.rpc('count_shared_groups', params: {
      'p_user_id': userId,
    });
    return (result as num?)?.toInt() ?? 0;
  }
}
