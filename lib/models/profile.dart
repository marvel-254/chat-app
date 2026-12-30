import 'avatar_config.dart';
import 'profile_theme.dart';

class Profile {
  final String id;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final String chatBackground;
  final String? chatBackgroundImagePath;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? about;
  final String photoVisibility;
  final String statusVisibility;
  final String aboutVisibility;
  final bool isPrivate;
  final DateTime? lastSeenAt;
  final bool readReceiptsEnabled;
  final Duration? defaultMessageExpiry;
  final Duration? autoLockTimer;
  final bool readByPeer;
  final ProfileTheme theme;

  // Gaming fields
  final String? gamePlatform;
  final String? gameUsername;
  final String? gameStatus;
  final String gameVisibility;

  // Digital avatar (null when hidden by privacy or not set)
  final AvatarConfig? avatarConfig;

  Profile({
    required this.id,
    required this.username,
    this.displayName,
    this.avatarUrl,
    this.chatBackground = '',
    this.chatBackgroundImagePath,
    required this.createdAt,
    required this.updatedAt,
    this.about,
    required this.photoVisibility,
    required this.statusVisibility,
    required this.aboutVisibility,
    this.isPrivate = false,
    this.lastSeenAt,
    required this.readReceiptsEnabled,
    this.defaultMessageExpiry,
    this.autoLockTimer,
    this.readByPeer = false,
    this.theme = const ProfileTheme(),
    this.gamePlatform,
    this.gameUsername,
    this.gameStatus,
    this.gameVisibility = 'everyone',
    this.avatarConfig,
  });

  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
        id: json['id'] as String,
        username: json['username'] as String,
        displayName: json['display_name'] as String?,
        avatarUrl: json['avatar_url'] as String?,
        chatBackground: json['chat_background'] as String? ?? 'default',
        chatBackgroundImagePath: json['chat_background_image_path'] as String?,
        createdAt: DateTime.parse(json['created_at'] as String),
        updatedAt: DateTime.parse(json['updated_at'] as String),
        about: json['about'] as String?,
        photoVisibility: json['photo_visibility'] as String? ?? 'everyone',
        statusVisibility: json['status_visibility'] as String? ?? 'everyone',
        aboutVisibility: json['about_visibility'] as String? ?? 'everyone',
        isPrivate: json['is_private'] as bool? ?? false,
        lastSeenAt: json['last_seen_at'] == null
            ? null
            : DateTime.parse(json['last_seen_at'] as String),
        readReceiptsEnabled: json['read_receipts_enabled'] as bool? ?? true,
        defaultMessageExpiry: parseInterval(json['default_message_expiry']),
        autoLockTimer: parseInterval(json['auto_lock_timer']),
        theme: ProfileTheme.fromJson(json),
        gamePlatform: json['game_platform'] as String?,
        gameUsername: json['game_username'] as String?,
        gameStatus: json['game_status'] as String?,
        gameVisibility: json['game_visibility'] as String? ?? 'everyone',
        avatarConfig: json['avatar_config'] == null
            ? null
            : AvatarConfig.fromStorage(json['avatar_config']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'display_name': displayName,
        'avatar_url': avatarUrl,
        'chat_background': chatBackground,
        'chat_background_image_path': chatBackgroundImagePath,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        ...theme.toJson(),
      };

  /// Display label for this profile (display name, else username).
  String get label {
    final name = displayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final user = username.trim();
    return user.isNotEmpty ? user : 'User';
  }

  /// The profile's persisted status message, if any.
  String? get statusMessage => theme.statusMessage;

  /// First character used for the avatar, uppercased.
  String get peerInitial {
    final name = label;
    return name.isNotEmpty ? name.trim()[0].toUpperCase() : '?';
  }
}

class Conversation {
  final String id;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<Message>? messages;
  final String? lastMessage;
  final DateTime? lastMessageAt;
  final String? peerId;
  final String? peerUsername;
  final String? peerDisplayName;
  final String? peerAvatarUrl;
  final AvatarConfig? peerAvatarConfig;
  final int unreadCount;
  final bool isLocked;
  final int missedCallCount;
  final bool isGroup;
  final String? groupId;
  final String? groupName;
  final String? groupAvatarPath;

  /// Direct-message request state returned by the conversation RPC. `null`
  /// means that this is a group or a legacy conversation without request state.
  final String? requestStatus;
  final String? requestDirection;

  /// Per-user state: this chat is hidden in the Archived section for the
  /// current account. Each participant has their own value.
  final bool isArchived;

  Conversation({
    required this.id,
    required this.createdAt,
    required this.updatedAt,
    this.messages,
    this.lastMessage,
    this.lastMessageAt,
    this.peerId,
    this.peerUsername,
    this.peerDisplayName,
    this.peerAvatarUrl,
    this.peerAvatarConfig,
    this.unreadCount = 0,
    this.isLocked = false,
    this.missedCallCount = 0,
    this.isGroup = false,
    this.groupId,
    this.groupName,
    this.groupAvatarPath,
    this.isArchived = false,
    this.requestStatus,
    this.requestDirection,
  });

  bool get isIncomingMessageRequest =>
      requestStatus == 'pending' && requestDirection == 'incoming';

  bool get isOutgoingMessageRequest =>
      requestStatus == 'pending' && requestDirection == 'outgoing';

  /// Declined incoming requests are hidden only for their recipient.
  bool get isHiddenMessageRequest =>
      requestStatus == 'declined' && requestDirection == 'incoming';

  /// The requester can send the first message, but the recipient must accept
  /// before replying. Legacy conversations and groups remain unrestricted.
  bool get canParticipateInMessages =>
      isGroup ||
      requestStatus == null ||
      requestStatus == 'accepted' ||
      isOutgoingMessageRequest;

  bool get canStartCall =>
      !isGroup && (requestStatus == null || requestStatus == 'accepted');

  factory Conversation.fromJson(Map<String, dynamic> json) => Conversation(
        id: json['id'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
        updatedAt: DateTime.parse(json['updated_at'] as String),
        messages: (json['messages'] as List?)
            ?.map((m) => Message.fromJson(m as Map<String, dynamic>))
            .toList(),
        lastMessage: json['last_message'] as String?,
        lastMessageAt: json['last_message_at'] == null
            ? null
            : DateTime.parse(json['last_message_at'] as String),
        peerId: json['peer_id'] as String?,
        peerUsername: json['peer_username'] as String?,
        peerDisplayName: json['peer_display_name'] as String?,
        peerAvatarUrl: json['peer_avatar_url'] as String?,
        peerAvatarConfig: json['peer_avatar_config'] == null
            ? null
            : AvatarConfig.fromStorage(json['peer_avatar_config']),
        unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
        isLocked: (json['is_locked'] as bool?) ?? false,
        missedCallCount: (json['missed_call_count'] as num?)?.toInt() ?? 0,
        isGroup: json['is_group'] as bool? ?? false,
        groupId: json['group_id'] as String?,
        groupName: json['group_name'] as String?,
        groupAvatarPath: json['group_avatar_path'] as String?,
        isArchived: json['is_archived'] as bool? ?? false,
        requestStatus: json['request_status'] as String?,
        requestDirection: json['request_direction'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        if (messages != null)
          'messages': messages!.map((message) => message.toJson()).toList(),
        'last_message': lastMessage,
        'last_message_at': lastMessageAt?.toIso8601String(),
        'peer_id': peerId,
        'peer_username': peerUsername,
        'peer_display_name': peerDisplayName,
        'peer_avatar_url': peerAvatarUrl,
        'peer_avatar_config': peerAvatarConfig?.toJson(),
        'unread_count': unreadCount,
        'is_locked': isLocked,
        'missed_call_count': missedCallCount,
        'is_group': isGroup,
        'group_id': groupId,
        'group_name': groupName,
        'group_avatar_path': groupAvatarPath,
        'is_archived': isArchived,
        'request_status': requestStatus,
        'request_direction': requestDirection,
      };

  /// The display name for the other participant, or the group name.
  String get peerLabel {
    if (isGroup) {
      final group = groupName?.trim();
      return group != null && group.isNotEmpty ? group : 'Group';
    }
    final name = peerDisplayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final user = peerUsername?.trim();
    if (user != null && user.isNotEmpty) return user;
    return 'Chat';
  }

  /// First character used for the avatar, uppercased.
  /// Derived directly from the real peer fields so a generic fallback label
  /// (e.g. "Chat") never produces a misleading initial; returns '?' if the
  /// peer has no display name or username.
  String get peerInitial {
    if (isGroup) {
      final group = groupName?.trim();
      return group != null && group.isNotEmpty ? group[0].toUpperCase() : 'G';
    }
    final name = peerDisplayName?.trim();
    if (name != null && name.isNotEmpty) return name[0].toUpperCase();
    final user = peerUsername?.trim();
    if (user != null && user.isNotEmpty) return user[0].toUpperCase();
    return '?';
  }

  /// Enough of a Profile to render the chat header before the full fetch.
  Profile? toPeerProfile() {
    if (isGroup) return null;
    final id = peerId;
    if (id == null || id.isEmpty) return null;
    return Profile(
      id: id,
      username: (peerUsername ?? '').trim().isEmpty ? 'user' : peerUsername!,
      displayName: peerDisplayName,
      avatarUrl: peerAvatarUrl,
      avatarConfig: peerAvatarConfig,
      createdAt: createdAt,
      updatedAt: updatedAt,
      photoVisibility: 'everyone',
      statusVisibility: 'everyone',
      aboutVisibility: 'everyone',
      readReceiptsEnabled: true,
    );
  }
}

class Message {
  final String id;
  final String conversationId;
  final String senderId;
  final String content;
  final String contentFormat;
  final DateTime createdAt;
  final DateTime? readAt;
  final DateTime? expiresAt;
  final DateTime? pinnedAt;
  final DateTime? editedAt;
  final String? originalContent;
  final bool readByPeer;
  final String? replyToId;
  final String? forwardFromId;
  final List<Map<String, dynamic>> reactions;

  Message({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.content,
    this.contentFormat = 'legacy_unversioned',
    required this.createdAt,
    this.readAt,
    this.expiresAt,
    this.pinnedAt,
    this.editedAt,
    this.originalContent,
    this.readByPeer = false,
    this.replyToId,
    this.forwardFromId,
    this.reactions = const [],
  });

  static List<Map<String, dynamic>> _decodeReactions(dynamic value) {
    if (value is! List) return const [];
    final decoded = <Map<String, dynamic>>[];
    for (final entry in value) {
      if (entry is! Map) continue;
      try {
        decoded.add(Map<String, dynamic>.from(entry));
      } catch (_) {
        // A malformed reaction must not discard the rest of the message.
      }
    }
    return decoded;
  }

  factory Message.fromJson(Map<String, dynamic> json) {
    final reads = json['message_reads'];
    final cachedRead = json['read_by_peer'];
    final format = json['content_format'];
    final messageReactions = json['message_reactions'];
    final rawReactions = messageReactions is List
        ? messageReactions
        : json['reactions'];
    return Message(
      id: json['id'] as String,
      conversationId: json['conversation_id'] as String,
      senderId: json['sender_id'] as String,
      content: json['content'] as String,
      contentFormat: format is String ? format : 'legacy_unversioned',
      createdAt: DateTime.parse(json['created_at'] as String),
      readAt: json['read_at'] != null
          ? DateTime.parse(json['read_at'] as String)
          : null,
      expiresAt: json['expires_at'] == null
          ? null
          : DateTime.parse(json['expires_at'] as String),
      pinnedAt: json['pinned_at'] == null
          ? null
          : DateTime.parse(json['pinned_at'] as String),
      editedAt: json['edited_at'] == null
          ? null
          : DateTime.parse(json['edited_at'] as String),
      originalContent: json['original_content'] as String?,
      // Database rows use message_reads; LocalCache persists the boolean
      // read_by_peer field emitted by toJson. Accept both representations.
      readByPeer: reads is List
          ? reads.isNotEmpty
          : cachedRead is bool
              ? cachedRead
              : false,
      replyToId: json['reply_to_id'] as String?,
      forwardFromId: json['forward_from_id'] as String?,
      // Likewise, retain reactions when loading the device-local cache.
      reactions: _decodeReactions(rawReactions),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'conversation_id': conversationId,
        'sender_id': senderId,
        'content': content,
        'content_format': contentFormat,
        'created_at': createdAt.toIso8601String(),
        'read_at': readAt?.toIso8601String(),
        'expires_at': expiresAt?.toIso8601String(),
        'pinned_at': pinnedAt?.toIso8601String(),
        'edited_at': editedAt?.toIso8601String(),
        'original_content': originalContent,
        'read_by_peer': readByPeer,
        'reply_to_id': replyToId,
        'forward_from_id': forwardFromId,
        'reactions': reactions,
      };
}

Duration? parseInterval(dynamic raw) {
  if (raw == null) return null;
  final str = raw.toString().trim();
  if (str.isEmpty ||
      str == '00:00:00' ||
      str == '0' ||
      str == '0 seconds' ||
      str == '00:00:00.000000') {
    return null; // Explicitly means "no expiry"
  }

  // Reject negative intervals explicitly
  if (str.startsWith('-')) return null;

  // Parse days
  final daysMatch = RegExp(r'(\d+(?:\.\d+)?)\s+days?').firstMatch(str);
  if (daysMatch != null) {
    final days = double.tryParse(daysMatch.group(1)!) ?? 0;
    if (days <= 0 || days > 365) return null; // Cap at 1 year
    final secs = (days * 86400).round();
    return Duration(seconds: secs);
  }

  // Parse hours
  final hoursMatch = RegExp(r'(\d+(?:\.\d+)?)\s+hours?').firstMatch(str);
  if (hoursMatch != null) {
    final hours = double.tryParse(hoursMatch.group(1)!) ?? 0;
    if (hours <= 0 || hours > 8760) return null; // Cap at 1 year
    final secs = (hours * 3600).round();
    return Duration(seconds: secs);
  }

  // Parse seconds (including "N secs" and "N seconds")
  final secsMatch = RegExp(r'(\d+)\s+secs?|\b(\d+)\s+seconds?').firstMatch(str);
  if (secsMatch != null) {
    final s = int.tryParse(secsMatch.group(1) ?? secsMatch.group(2) ?? '') ?? 0;
    if (s <= 0) return null;
    if (s > 31536000) return null; // Cap at 1 year (365 days)
    return Duration(seconds: s);
  }

  // Parse HH:MM:SS format
  final parts = str.split(':');
  if (parts.length == 3) {
    final hours = int.tryParse(parts[0]) ?? 0;
    final mins = int.tryParse(parts[1]) ?? 0;
    final secs = double.tryParse(parts[2]) ?? 0.0;
    if (hours < 0 || mins < 0 || secs < 0) return null;
    if (hours > 8760) return null; // Cap
    final dur = Duration(hours: hours, minutes: mins, seconds: secs.floor());
    if (dur == Duration.zero) return null;
    if (dur > const Duration(days: 365)) return null; // Cap at 1 year
    return dur;
  }

  // Unrecognized format - reject rather than guess
  return null;
}

class FriendSuggestion {
  final String userId;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final AvatarConfig? avatarConfig;
  final DateTime? lastSeenAt;
  final bool isOnline;
  final int mutualCount;
  final String suggestionReason;
  final String suggestionType;
  final bool isFollowing;
  final bool isCloseFriend;
  final String? profileStatus;
  final String? profileColor;

  FriendSuggestion({
    required this.userId,
    required this.username,
    this.displayName,
    this.avatarUrl,
    this.avatarConfig,
    this.lastSeenAt,
    required this.isOnline,
    required this.mutualCount,
    required this.suggestionReason,
    required this.suggestionType,
    required this.isFollowing,
    required this.isCloseFriend,
    this.profileStatus,
    this.profileColor,
  });

  FriendSuggestion withFollowing(bool following) => FriendSuggestion(
        userId: userId,
        username: username,
        displayName: displayName,
        avatarUrl: avatarUrl,
        avatarConfig: avatarConfig,
        lastSeenAt: lastSeenAt,
        isOnline: isOnline,
        mutualCount: mutualCount,
        suggestionReason: suggestionReason,
        suggestionType: suggestionType,
        isFollowing: following,
        isCloseFriend: isCloseFriend,
        profileStatus: profileStatus,
        profileColor: profileColor,
      );

  factory FriendSuggestion.fromJson(Map<String, dynamic> json) {
    final userId = json['user_id'] as String;
    return FriendSuggestion(
      userId: userId,
      username: json['username'] as String,
      displayName: json['display_name'] as String?,
      avatarUrl: json['avatar_url'] as String?,
      avatarConfig: json['avatar_config'] == null
          ? null
          : AvatarConfig.fromStorage(json['avatar_config']),
      lastSeenAt: json['last_seen_at'] == null
          ? null
          : DateTime.parse(json['last_seen_at'] as String),
      isOnline: json['is_online'] as bool? ?? false,
      mutualCount: (json['mutual_count'] as num?)?.toInt() ?? 0,
      suggestionReason:
          json['suggestion_reason'] as String? ?? 'Suggested for you',
      suggestionType:
          json['suggestion_type'] as String? ?? 'People you may know',
      isFollowing: json['is_following'] as bool? ?? false,
      isCloseFriend: json['is_close_friend'] as bool? ?? false,
      profileStatus: json['profile_status'] as String?,
      profileColor: json['profile_color'] as String?,
    );
  }

  String get label {
    final name = displayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final user = username.trim();
    return user.isNotEmpty ? user : 'User';
  }

  String get peerInitial {
    final name = label;
    return name.isNotEmpty ? name.trim()[0].toUpperCase() : '?';
  }

  Map<String, dynamic> toJson() => {
        'user_id': userId,
        'username': username,
        'display_name': displayName,
        'avatar_url': avatarUrl,
        'last_seen_at': lastSeenAt?.toIso8601String(),
        'is_online': isOnline,
        'mutual_count': mutualCount,
        'suggestion_reason': suggestionReason,
        'suggestion_type': suggestionType,
        'is_following': isFollowing,
        'is_close_friend': isCloseFriend,
        'profile_status': profileStatus,
        'profile_color': profileColor,
      };
}

class StatusPost {
  final String id;
  final String userId;
  final String? content;
  final String? mediaPath;
  final String? mediaType;
  final String? mood;
  final String privacy;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String? userUsername;
  final String? userDisplayName;
  final String? userAvatarUrl;
  final AvatarConfig? userAvatarConfig;
  final String? imageDescription;
  final String? backgroundStyle;
  final String? backgroundColor;
  final String? textAlign;
  final double mediaScale;
  final double mediaOffsetX;
  final double mediaOffsetY;

  StatusPost({
    required this.id,
    required this.userId,
    this.content,
    this.mediaPath,
    this.mediaType,
    this.mood,
    this.privacy = 'contacts',
    required this.createdAt,
    required this.expiresAt,
    this.userUsername,
    this.userDisplayName,
    this.userAvatarUrl,
    this.userAvatarConfig,
    this.imageDescription,
    this.backgroundStyle,
    this.backgroundColor,
    this.textAlign,
    this.mediaScale = 1.0,
    this.mediaOffsetX = 0.0,
    this.mediaOffsetY = 0.0,
  });

  factory StatusPost.fromJson(Map<String, dynamic> json) {
    final profile = json['profiles'] as Map<String, dynamic>?;
    return StatusPost(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      content: json['content'] as String?,
      mediaPath: json['media_path'] as String?,
      mediaType: json['media_type'] as String?,
      mood: json['mood'] as String?,
      privacy: json['privacy'] as String? ?? 'contacts',
      createdAt: DateTime.parse(json['created_at'] as String),
      expiresAt: DateTime.parse(json['expires_at'] as String),
      userUsername: profile?['username'] as String?,
      userDisplayName: profile?['display_name'] as String?,
      userAvatarUrl: profile?['avatar_url'] as String?,
      userAvatarConfig: profile?['avatar_config'] == null
          ? null
          : AvatarConfig.fromStorage(profile!['avatar_config']),
      imageDescription: json['image_description'] as String?,
      backgroundStyle: json['background_style'] as String?,
      backgroundColor: json['background_color'] as String?,
      textAlign: json['text_align'] as String?,
      mediaScale: (json['media_scale'] as num?)?.toDouble() ?? 1.0,
      mediaOffsetX: (json['media_offset_x'] as num?)?.toDouble() ?? 0.0,
      mediaOffsetY: (json['media_offset_y'] as num?)?.toDouble() ?? 0.0,
    );
  }

  String get userLabel {
    final name = userDisplayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final user = userUsername?.trim();
    if (user != null && user.isNotEmpty) return user;
    return 'Someone';
  }

  String get userInitial {
    final name = userLabel.trim();
    return name.isNotEmpty ? name[0].toUpperCase() : '?';
  }

  bool get hasMedia {
    final path = mediaPath?.trim();
    return path != null && path.isNotEmpty;
  }

  bool get hasText {
    final text = content?.trim();
    return text != null && text.isNotEmpty;
  }
}

/// Poll attached to a conversation message.
class Poll {
  final String id;
  final String messageId;
  final String conversationId;
  final String creatorId;
  final String question;
  final bool allowsMultiple;
  final DateTime? expiresAt;
  final DateTime createdAt;
  final List<PollOption> options;
  final int totalVotes;
  final String? myVoteText;

  Poll({
    required this.id,
    required this.messageId,
    required this.conversationId,
    required this.creatorId,
    required this.question,
    required this.allowsMultiple,
    required this.createdAt,
    this.expiresAt,
    this.options = const [],
    this.totalVotes = 0,
    this.myVoteText,
  });

  factory Poll.fromJson(Map<String, dynamic> json) => Poll(
        id: json['id'] as String,
        messageId: json['message_id'] as String,
        conversationId: json['conversation_id'] as String,
        creatorId: json['creator_id'] as String,
        question: json['question'] as String,
        allowsMultiple: json['allows_multiple'] as bool? ?? false,
        expiresAt: json['expires_at'] == null
            ? null
            : DateTime.parse(json['expires_at'] as String),
        createdAt: json['created_at'] == null
            ? DateTime.now()
            : DateTime.parse(json['created_at'] as String),
        options: (json['options'] as List?)
                ?.map((e) => PollOption.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
        totalVotes: (json['total_votes'] as num?)?.toInt() ?? 0,
      );

  bool get hasExpired =>
      expiresAt != null && expiresAt!.isBefore(DateTime.now());
}

class PollOption {
  final String id;
  final String text;
  final int position;
  final int voteCount;
  final bool votedByMe;

  PollOption({
    required this.id,
    required this.text,
    required this.position,
    this.voteCount = 0,
    this.votedByMe = false,
  });

  factory PollOption.fromJson(Map<String, dynamic> json) => PollOption(
        id: json['id'] as String,
        text: json['text'] as String,
        position: (json['position'] as num?)?.toInt() ?? 0,
        voteCount: (json['vote_count'] as num?)?.toInt() ?? 0,
        votedByMe: json['voted_by_me'] as bool? ?? false,
      );
}
