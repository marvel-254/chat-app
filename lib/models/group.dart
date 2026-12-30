import 'avatar_config.dart';

/// A private, invite-only group. Each group owns one conversation.
class ChatGroup {
  const ChatGroup({
    required this.id,
    required this.name,
    this.description,
    this.avatarPath,
    required this.ownerId,
    required this.createdAt,
    required this.updatedAt,
    required this.memberCount,
    required this.myRole,
    this.conversationId,
    this.eventCount = 0,
    this.activePollCount = 0,
    this.topicCount = 0,
    this.isAnnouncementEnabled = false,
  });

  final String id;
  final String name;
  final String? description;
  final String? avatarPath;
  final String ownerId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int memberCount;
  final String myRole;
  final String? conversationId;
  final int eventCount;
  final int activePollCount;
  final int topicCount;
  final bool isAnnouncementEnabled;

  bool get isOwner => myRole == 'owner';
  bool get isAdmin => myRole == 'owner' || myRole == 'admin';

  factory ChatGroup.fromJson(Map<String, dynamic> json) => ChatGroup(
        id: json['id'] as String,
        name: json['name'] as String? ?? '',
        description: json['description'] as String?,
        avatarPath: json['avatar_path'] as String?,
        ownerId: json['owner_id'] as String? ?? '',
        createdAt: _date(json['created_at']),
        updatedAt: _date(json['updated_at']),
        memberCount: (json['member_count'] as num?)?.toInt() ?? 0,
        myRole: json['my_role'] as String? ?? 'member',
        conversationId: json['conversation_id'] as String?,
        eventCount: (json['event_count'] as num?)?.toInt() ?? 0,
        activePollCount: (json['active_poll_count'] as num?)?.toInt() ?? 0,
        topicCount: (json['topic_count'] as num?)?.toInt() ?? 0,
        isAnnouncementEnabled: json['is_announcement_enabled'] as bool? ?? false,
      );

  ChatGroup copyWith({
    String? name,
    String? description,
    String? avatarPath,
    int? memberCount,
    String? myRole,
    String? conversationId,
    DateTime? updatedAt,
    int? eventCount,
    int? activePollCount,
    int? topicCount,
    bool? isAnnouncementEnabled,
  }) =>
      ChatGroup(
        id: id,
        name: name ?? this.name,
        description: description ?? this.description,
        avatarPath: avatarPath ?? this.avatarPath,
        ownerId: ownerId,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        memberCount: memberCount ?? this.memberCount,
        myRole: myRole ?? this.myRole,
        conversationId: conversationId ?? this.conversationId,
        eventCount: eventCount ?? this.eventCount,
        activePollCount: activePollCount ?? this.activePollCount,
        topicCount: topicCount ?? this.topicCount,
        isAnnouncementEnabled:
            isAnnouncementEnabled ?? this.isAnnouncementEnabled,
      );
}

class ChatGroupMember {
  const ChatGroupMember({
    required this.userId,
    required this.displayName,
    required this.username,
    this.avatarUrl,
    this.avatarConfig,
    required this.joinedAt,
    required this.role,
  });

  final String userId;
  final String displayName;
  final String username;
  final String? avatarUrl;
  final AvatarConfig? avatarConfig;
  final DateTime joinedAt;
  final String role;

  bool get isOwner => role == 'owner';
  bool get isAdmin => role == 'owner' || role == 'admin';

  factory ChatGroupMember.fromJson(Map<String, dynamic> json) =>
      ChatGroupMember(
        userId: json['user_id'] as String? ?? '',
        displayName: json['display_name'] as String? ?? 'Member',
        username: json['username'] as String? ?? '',
        avatarUrl: json['avatar_url'] as String?,
        avatarConfig: json['avatar_config'] == null
            ? null
            : AvatarConfig.fromStorage(json['avatar_config']),
        joinedAt: _date(json['joined_at']),
        role: json['role'] as String? ?? 'member',
      );
}

/// An invitation addressed to the signed-in user.
class GroupInvite {
  const GroupInvite({
    required this.id,
    required this.groupId,
    required this.groupName,
    this.avatarPath,
    required this.inviterName,
    required this.createdAt,
  });

  final String id;
  final String groupId;
  final String groupName;
  final String? avatarPath;
  final String inviterName;
  final DateTime createdAt;

  factory GroupInvite.fromJson(Map<String, dynamic> json) => GroupInvite(
        id: json['invite_id'] as String? ?? '',
        groupId: json['group_id'] as String? ?? '',
        groupName: json['group_name'] as String? ?? '',
        avatarPath: json['avatar_path'] as String?,
        inviterName: json['inviter_name'] as String? ?? 'Someone',
        createdAt: _date(json['created_at']),
      );
}

/// A pending invitation visible to a group's owner/admins.
class GroupPendingInvite {
  const GroupPendingInvite({
    required this.inviteId,
    required this.inviteeId,
    required this.inviteeName,
    required this.createdAt,
  });

  final String inviteId;
  final String inviteeId;
  final String inviteeName;
  final DateTime createdAt;

  factory GroupPendingInvite.fromJson(Map<String, dynamic> json) =>
      GroupPendingInvite(
        inviteId: json['invite_id'] as String? ?? '',
        inviteeId: json['invitee_id'] as String? ?? '',
        inviteeName: json['invitee_name'] as String? ?? 'Someone',
        createdAt: _date(json['created_at']),
      );
}

DateTime _date(Object? value) {
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
  return DateTime.now();
}
