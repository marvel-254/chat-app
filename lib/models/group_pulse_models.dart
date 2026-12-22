/// Notification preference for groups
enum GroupNotificationPreference {
  allActivity,
  mentionsOnly,
  repliesOnly,
  announcementsOnly,
  muted;

  String get value {
    switch (this) {
      case GroupNotificationPreference.allActivity:
        return 'all_activity';
      case GroupNotificationPreference.mentionsOnly:
        return 'mentions_only';
      case GroupNotificationPreference.repliesOnly:
        return 'replies_only';
      case GroupNotificationPreference.announcementsOnly:
        return 'announcements_only';
      case GroupNotificationPreference.muted:
        return 'muted';
    }
  }

  factory GroupNotificationPreference.fromString(String value) {
    switch (value) {
      case 'all_activity':
        return GroupNotificationPreference.allActivity;
      case 'mentions_only':
        return GroupNotificationPreference.mentionsOnly;
      case 'replies_only':
        return GroupNotificationPreference.repliesOnly;
      case 'announcements_only':
        return GroupNotificationPreference.announcementsOnly;
      case 'muted':
        return GroupNotificationPreference.muted;
      default:
        return GroupNotificationPreference.allActivity;
    }
  }
}

/// Represents a group announcement
class GroupAnnouncement {
  const GroupAnnouncement({
    required this.id,
    required this.groupId,
    required this.adminId,
    required this.content,
    this.mediaPath,
    this.mediaType,
    this.title,
    this.pinned = false,
    this.expiresAt,
    this.createdAt,
    this.readBy = const {},
  });

  final String id;
  final String groupId;
  final String adminId;
  final String content;
  final String? mediaPath;
  final String? mediaType; // 'image', 'video', 'file'
  final String? title;
  final bool pinned;
  final DateTime? expiresAt;
  final DateTime? createdAt;
  final Set<String> readBy;

  factory GroupAnnouncement.fromJson(Map<String, dynamic> json) => GroupAnnouncement(
        id: json['id'] as String? ?? '',
        groupId: json['group_id'] as String? ?? '',
        adminId: json['admin_id'] as String? ?? '',
        content: json['content'] as String? ?? '',
        mediaPath: json['media_path'] as String?,
        mediaType: json['media_type'] as String?,
        title: json['title'] as String?,
        pinned: json['pinned'] as bool? ?? false,
        expiresAt: json['expires_at'] != null
            ? DateTime.tryParse(json['expires_at'] as String?) ?? null
            : null,
        createdAt: json['created_at'] != null
            ? DateTime.tryParse(json['created_at'] as String?) ?? null
            : null,
        readBy: (json['read_by'] as List?)
                ?.map((id) => id as String)
                .toSet() ??
            {};
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'group_id': groupId,
        'admin_id': adminId,
        'content': content,
        'media_path': mediaPath,
        'media_type': mediaType,
        'title': title,
        'pinned': pinned,
        'expires_at': expiresAt?.toIso8601String(),
        'created_at': createdAt?.toIso8601String(),
        'read_by': readBy.toList(),
      };
}

/// Represents a group event
class GroupEvent {
  const GroupEvent({
    required this.id,
    required this.groupId,
    required this.title,
    required this.description,
    required this.startDateTime,
    required this.endDateTime,
    this.timezone,
    this.location,
    this.onlineMeetingUrl,
    required this.creatorId,
    this.rsvpDeadline,
    this.attendanceLimit,
    this.plusOneSupport = false,
    this.pinned = false,
    this.cancelled = false,
    this.createdAt,
    this.updatedAt,
    required this.rsvpStates,
  });

  final String id;
  final String groupId;
  final String title;
  final String description;
  final DateTime startDateTime;
  final DateTime endDateTime;
  final String? timezone;
  final String? location;
  final String? onlineMeetingUrl;
  final String creatorId;
  final DateTime? rsvpDeadline;
  final int? attendanceLimit;
  final bool plusOneSupport;
  final bool pinned;
  final bool cancelled;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final Map<String, RSVPState> rsvpStates;

  factory GroupEvent.fromJson(Map<String, dynamic> json) => GroupEvent(
        id: json['id'] as String? ?? '',
        groupId: json['group_id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        description: json['description'] as String? ?? '',
        startDateTime: json['start_date_time'] != null
            ? DateTime.tryParse(json['start_date_time'] as String?) ??
                DateTime.now()
            : DateTime.now(),
        endDateTime: json['end_date_time'] != null
            ? DateTime.tryParse(json['end_date_time'] as String?) ??
                DateTime.now()
            : DateTime.now(),
        timezone: json['timezone'] as String?,
        location: json['location'] as String?,
        onlineMeetingUrl: json['online_meeting_url'] as String?,
        creatorId: json['creator_id'] as String? ?? '',
        rsvpDeadline: json['rsvp_deadline'] != null
            ? DateTime.tryParse(json['rsvp_deadline'] as String?) ?? null
            : null,
        attendanceLimit: json['attendance_limit'] as int?,
        plusOneSupport: json['plus_one_support'] as bool? ?? false,
        pinned: json['pinned'] as bool? ?? false,
        cancelled: json['cancelled'] as bool? ?? false,
        createdAt: json['created_at'] != null
            ? DateTime.tryParse(json['created_at'] as String?) ?? null
            : null,
        updatedAt: json['updated_at'] != null
            ? DateTime.tryParse(json['updated_at'] as String?) ?? null
            : null,
        rsvpStates: _parseRsvpStates(json['rsvp_states'] as Map<dynamic, dynamic>?),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'group_id': groupId,
        'title': title,
        'description': description,
        'start_date_time': startDateTime.toIso8601String(),
        'end_date_time': endDateTime.toIso8601String(),
        'timezone': timezone,
        'location': location,
        'online_meeting_url': onlineMeetingUrl,
        'creator_id': creatorId,
        'rsvp_deadline': rsvpDeadline?.toIso8601String(),
        'attendance_limit': attendanceLimit,
        'plus_one_support': plusOneSupport,
        'pinned': pinned,
        'cancelled': cancelled,
        'created_at': createdAt?.toIso8601String(),
        'updated_at': updatedAt?.toIso8601String(),
        'rsvp_states': rsvpStates.map((k, v) => MapEntry(k, v.value)),
      };
}

enum RSVPState {
  going,
  maybe,
  notGoing;

  String get value {
    switch (this) {
      case RSVPState.going:
        return 'going';
      case RSVPState.maybe:
        return 'maybe';
      case RSVPState.notGoing:
        return 'not_going';
    }
  }

  factory RSVPState.fromString(String value) {
    switch (value) {
      case 'going':
        return RSVPState.going;
      case 'maybe':
        return RSVPState.maybe;
      case 'not_going':
        return RSVPState.notGoing;
      default:
        return RSVPState.going;
    }
  }
}

/// Represents a discussion topic
class GroupTopic {
  const GroupTopic({
    required this.id,
    required this.groupId,
    required this.name,
    this.description,
    this.icon,
    this.isGeneral = false,
    this.messageCount = 0,
    this.unreadCount = 0,
    this.notificationPreference =
        GroupTopicNotificationPreference.allMessages,
    this.pinnedMessageId,
  });

  final String id;
  final String groupId;
  final String name;
  final String? description;
  final String? icon;
  final bool isGeneral;
  final int messageCount;
  final int unreadCount;
  final GroupTopicNotificationPreference notificationPreference;
  final String? pinnedMessageId;

  factory GroupTopic.fromJson(Map<String, dynamic> json) => GroupTopic(
        id: json['id'] as String? ?? '',
        groupId: json['group_id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        description: json['description'] as String?,
        icon: json['icon'] as String?,
        isGeneral: json['is_general'] as bool? ?? false,
        messageCount: (json['message_count'] as num?)?.toInt() ?? 0,
        unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
        notificationPreference:
            _parseTopicNotificationPreference(
                json['notification_preference'] as String?),
        pinnedMessageId: json['pinned_message_id'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'group_id': groupId,
        'name': name,
        'description': description,
        'icon': icon,
        'is_general': isGeneral,
        'message_count': messageCount,
        'unread_count': unreadCount,
        'notification_preference': notificationPreference.value,
        'pinned_message_id': pinnedMessageId,
      };
}

enum GroupTopicNotificationPreference {
  allMessages,
  mentionsOnly,
  repliesOnly,
  muted;

  String get value {
    switch (this) {
      case GroupTopicNotificationPreference.allMessages:
        return 'all_messages';
      case GroupTopicNotificationPreference.mentionsOnly:
        return 'mentions_only';
      case GroupTopicNotificationPreference.repliesOnly:
        return 'replies_only';
      case GroupTopicNotificationPreference.muted:
        return 'muted';
    }
  }

  factory GroupTopicNotificationPreference.fromString(String value) {
    switch (value) {
      case 'all_messages':
        return GroupTopicNotificationPreference.allMessages;
      case 'mentions_only':
        return GroupTopicNotificationPreference.mentionsOnly;
      case 'replies_only':
        return GroupTopicNotificationPreference.repliesOnly;
      case 'muted':
        return GroupTopicNotificationPreference.muted;
      default:
        return GroupTopicNotificationPreference.allMessages;
    }
  }
}

/// Represents shared media in a group
class GroupMedia {
  const GroupMedia({
    required this.id,
    required this.groupId,
    required this.url,
    required this.messageId,
    required this.uploaderId,
    required this.createdAt,
    this.mediaType, // 'photo', 'video', 'document', 'link'
    this.caption,
    this.width,
    this.height,
    this.fileSize,
  });

  final String id;
  final String groupId;
  final String url;
  final String messageId;
  final String uploaderId;
  final DateTime createdAt;
  final String? mediaType;
  final String? caption;
  final int? width;
  final int? height;
  final int? fileSize;

  factory GroupMedia.fromJson(Map<String, dynamic> json) => GroupMedia(
        id: json['id'] as String? ?? '',
        groupId: json['group_id'] as String? ?? '',
        url: json['url'] as String? ?? '',
        messageId: json['message_id'] as String? ?? '',
        uploaderId: json['uploader_id'] as String? ?? '',
        createdAt: json['created_at'] != null
            ? DateTime.tryParse(json['created_at'] as String?) ?? DateTime.now()
            : DateTime.now(),
        mediaType: json['media_type'] as String?,
        caption: json['caption'] as String?,
        width: json['width'] as int?,
        height: json['height'] as int?,
        fileSize: json['file_size'] as int?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'group_id': groupId,
        'url': url,
        'message_id': messageId,
        'uploader_id': uploaderId,
        'created_at': createdAt.toIso8601String(),
        'media_type': mediaType,
        'caption': caption,
        'width': width,
        'height': height,
        'file_size': fileSize,
      };
}

/// Parse RSVP states from JSON map
Map<String, RSVPState> _parseRsvpStates(
    Map<dynamic, dynamic>? json) {
  if (json == null) return {};
  final result = <String, RSVPState>{};
  json.forEach((key, value) {
    final String userId = key as String;
    final String state = value as String;
    result[userId] = RSVPState.fromString(state);
  });
  return result;
}

/// Parse topic notification preference from String
GroupTopicNotificationPreference _parseTopicNotificationPreference(
        String? value) =>
    value != null
        ? GroupTopicNotificationPreference.fromString(value)
        : GroupTopicNotificationPreference.allMessages;
