import 'package:flutter/foundation.dart';

import 'avatar_config.dart';

/// The six BRO post reaction emojis. This set is the single source of truth
/// for the client and must stay in sync with the DB CHECK on
/// `post_reactions.emoji`. Uses explicit VS16 codepoints so rendering is
/// consistent across Android and web.
const List<String> kPostReactionEmojis = ['❤️', '😂', '🔥', '😮', '😢', '👏'];

int _parsePostCount(Object? value) {
  final number = value is num
      ? value
      : num.tryParse(value?.toString() ?? '');
  if (number == null || !number.isFinite) return 0;
  return number.clamp(0, 1000000000).toInt();
}

int? _parseDimension(Object? value) {
  final number = value is num
      ? value
      : num.tryParse(value?.toString() ?? '');
  if (number == null || !number.isFinite) return null;
  return number.clamp(0, 1000000).toInt();
}

/// Author snapshot embedded in feed rows (denormalised by the feed RPC).
@immutable
class PostAuthor {
  const PostAuthor({
    required this.id,
    required this.username,
    this.displayName,
    this.avatarUrl,
    this.avatarConfig,
  });

  final String id;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final AvatarConfig? avatarConfig;

  factory PostAuthor.fromJson(Map<String, dynamic> json) => PostAuthor(
        id: json['id'] as String,
        username: json['username'] as String? ?? '',
        displayName: json['display_name'] as String?,
        avatarUrl: json['avatar_url'] as String?,
        avatarConfig: json['avatar_config'] == null &&
                json['author_avatar_config'] == null
            ? null
            : AvatarConfig.fromStorage(
                json['avatar_config'] ?? json['author_avatar_config']),
      );

  /// Display label (display name, else username, else fallback).
  String get label {
    final name = displayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final user = username.trim();
    return user.isNotEmpty ? user : 'Bro';
  }

  /// First letter used as a fallback avatar.
  String get initial {
    final label = this.label;
    return label.trim().isNotEmpty ? label.trim()[0].toUpperCase() : '?';
  }
}

/// One media object in a post's ordered carousel.
@immutable
class PostMedia {
  const PostMedia({required this.path, this.width, this.height});

  final String path;
  final int? width;
  final int? height;

  factory PostMedia.fromJson(Map<String, dynamic> json) => PostMedia(
        path: json['path'] as String,
        // PostgREST can decode JSON numbers as either int or double depending
        // on the payload. Accept both instead of dropping the whole post.
        width: _parseDimension(json['width']),
        height: _parseDimension(json['height']),
      );

  Map<String, dynamic> toJson() => {
        'path': path,
        if (width != null) 'width': width,
        if (height != null) 'height': height,
      };
}

/// A single image post on BRO.
@immutable
class BroPost {
  const BroPost({
    required this.id,
    required this.userId,
    required this.author,
    required this.media,
    this.caption,
    this.imageDescription,
    this.visibility = 'everyone',
    required this.createdAt,
    required this.updatedAt,
    this.reactionCount = 0,
    this.myReaction,
    this.commentCount = 0,
    this.viewerHasSaved = false,
    this.isFollowing = false,
    this.isHidden = false,
    this.reactionBreakdown = const {},
    this.savedAt,
  });

  final String id;
  final String userId;
  final PostAuthor author;
  final List<PostMedia> media;
  final String? caption;
  final String? imageDescription;
  final String visibility;
  final DateTime createdAt;
  final DateTime updatedAt;

  // Aggregates (provided by the feed RPC / refreshed optimistically).
  final int reactionCount;
  final String? myReaction;
  final int commentCount;
  final bool viewerHasSaved;
  final bool isFollowing;
  final bool isHidden;

  /// Emoji -> count from the feed RPC (no extra network round trips).
  final Map<String, int> reactionBreakdown;
  final DateTime? savedAt;

  bool get isMultiImage => media.length > 1;

  factory BroPost.fromJson(Map<String, dynamic> json) {
    final rawMedia = json['media'];
    final mediaList = rawMedia is List
        ? rawMedia
            .whereType<Map>()
            .map((m) => PostMedia.fromJson(Map<String, dynamic>.from(m)))
            .toList()
        : <PostMedia>[];
    return BroPost(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      author: PostAuthor.fromJson({
        'id': json['user_id'],
        'username': json['author_username'],
        'display_name': json['author_display_name'],
        'avatar_url': json['author_avatar_url'],
        'avatar_config': json['author_avatar_config'],
      }),
      media: mediaList,
      caption: json['caption'] as String?,
      imageDescription: json['image_description'] as String?,
      visibility: json['visibility'] as String? ?? 'everyone',
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: json['updated_at'] == null
          ? DateTime.parse(json['created_at'] as String)
          : DateTime.parse(json['updated_at'] as String),
      reactionCount: _parsePostCount(json['reaction_count']),
      myReaction: json['my_reaction'] as String?,
      commentCount: _parsePostCount(json['comment_count']),
      viewerHasSaved: json['viewer_has_saved'] as bool? ?? false,
      isFollowing: json['is_following'] as bool? ?? false,
      isHidden: json['is_hidden'] as bool? ?? false,
      reactionBreakdown: _parseBreakdown(json['reaction_breakdown']),
      savedAt: json['saved_at'] == null
          ? null
          : DateTime.parse(json['saved_at'] as String),
    );
  }

  static Map<String, int> _parseBreakdown(Object? raw) {
    if (raw is! Map) return const {};
    return {
      for (final e in raw.entries)
        if (e.key is String && e.value != null)
          e.key as String: _parsePostCount(e.value),
    };
  }

  BroPost copyWith({
    String? userId,
    PostAuthor? author,
    List<PostMedia>? media,
    String? caption,
    bool clearCaption = false,
    String? imageDescription,
    bool clearImageDescription = false,
    String? visibility,
    DateTime? createdAt,
    DateTime? updatedAt,
    int? reactionCount,
    String? myReaction,
    bool clearMyReaction = false,
    int? commentCount,
    bool? viewerHasSaved,
    bool? isFollowing,
    bool? isHidden,
    Map<String, int>? reactionBreakdown,
    DateTime? savedAt,
    bool clearSavedAt = false,
  }) {
    return BroPost(
      id: id,
      userId: userId ?? this.userId,
      author: author ?? this.author,
      media: media ?? this.media,
      caption: clearCaption ? null : (caption ?? this.caption),
      imageDescription: clearImageDescription
          ? null
          : (imageDescription ?? this.imageDescription),
      visibility: visibility ?? this.visibility,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      reactionCount: reactionCount ?? this.reactionCount,
      myReaction: clearMyReaction ? null : (myReaction ?? this.myReaction),
      commentCount: commentCount ?? this.commentCount,
      viewerHasSaved: viewerHasSaved ?? this.viewerHasSaved,
      isFollowing: isFollowing ?? this.isFollowing,
      isHidden: isHidden ?? this.isHidden,
      reactionBreakdown: reactionBreakdown ?? this.reactionBreakdown,
      savedAt: clearSavedAt ? null : (savedAt ?? this.savedAt),
    );
  }
}

/// Result of a feed page fetch.
@immutable
class PostsPage {
  const PostsPage({required this.posts, required this.hasMore});

  final List<BroPost> posts;
  final bool hasMore;
}

/// Reaction row used by the summary sheet.
@immutable
class PostReactionEntry {
  const PostReactionEntry({
    required this.postId,
    required this.userId,
    required this.emoji,
    required this.createdAt,
    this.username,
    this.displayName,
    this.avatarUrl,
    this.avatarConfig,
  });

  final String postId;
  final String userId;
  final String emoji;
  final DateTime createdAt;
  final String? username;
  final String? displayName;
  final String? avatarUrl;
  final AvatarConfig? avatarConfig;

  factory PostReactionEntry.fromJson(Map<String, dynamic> json) =>
      PostReactionEntry(
        postId: json['post_id'] as String,
        userId: json['user_id'] as String,
        emoji: json['emoji'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
        username: json['username'] as String?,
        displayName: json['display_name'] as String?,
        avatarUrl: json['avatar_url'] as String?,
        avatarConfig: json['avatar_config'] == null &&
                json['author_avatar_config'] == null
            ? null
            : AvatarConfig.fromStorage(
                json['avatar_config'] ?? json['author_avatar_config']),
      );
}

/// A comment on a post.
@immutable
class PostComment {
  const PostComment({
    required this.id,
    required this.postId,
    required this.userId,
    required this.content,
    required this.createdAt,
    this.updatedAt,
    this.parentId,
    this.username,
    this.displayName,
    this.avatarUrl,
    this.avatarConfig,
    this.replyToUserId,
    this.replyToUsername,
    this.replyToContent,
    this.reactionCount = 0,
    this.myReaction,
  });

  final String id;
  final String postId;
  final String userId;
  final String content;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final String? parentId;
  final String? username;
  final String? displayName;
  final String? avatarUrl;
  final AvatarConfig? avatarConfig;
  final String? replyToUserId;
  final String? replyToUsername;
  final String? replyToContent;
  final int reactionCount;
  final String? myReaction;

  bool get isEdited =>
      updatedAt != null && updatedAt!.difference(createdAt).inSeconds > 5;

  String get authorLabel {
    final name = displayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final user = username?.trim();
    return user != null && user.isNotEmpty ? user : 'Bro';
  }

  factory PostComment.fromJson(Map<String, dynamic> json) => PostComment(
        id: json['id'] as String,
        postId: json['post_id'] as String,
        userId: json['user_id'] as String,
        content: json['content'] as String? ?? '',
        createdAt: DateTime.parse(json['created_at'] as String),
        updatedAt: json['updated_at'] == null
            ? null
            : DateTime.parse(json['updated_at'] as String),
        parentId: json['parent_id'] as String?,
        username: json['username'] as String? ??
            json['author_username'] as String?,
        displayName: json['display_name'] as String? ??
            json['author_display_name'] as String?,
        avatarUrl: json['avatar_url'] as String? ??
            json['author_avatar_url'] as String?,
        avatarConfig: json['avatar_config'] == null &&
                json['author_avatar_config'] == null
            ? null
            : AvatarConfig.fromStorage(
                json['avatar_config'] ?? json['author_avatar_config']),
        replyToUserId: json['reply_to_user_id'] as String?,
        replyToUsername: json['reply_to_username'] as String?,
        replyToContent: json['reply_to_content'] as String?,
        reactionCount: _parsePostCount(json['reaction_count']),
        myReaction: json['my_reaction'] as String?,
      );

  PostComment copyWith({
    String? content,
    DateTime? updatedAt,
    bool clearUpdatedAt = false,
    int? reactionCount,
    String? myReaction,
    bool clearMyReaction = false,
    String? replyToUserId,
    String? replyToUsername,
    String? replyToContent,
    bool clearReplyContext = false,
  }) =>
      PostComment(
        id: id,
        postId: postId,
        userId: userId,
        content: content ?? this.content,
        createdAt: createdAt,
        updatedAt: clearUpdatedAt ? null : (updatedAt ?? this.updatedAt),
        parentId: parentId,
        username: username,
        displayName: displayName,
        avatarUrl: avatarUrl,
        avatarConfig: avatarConfig,
        replyToUserId: clearReplyContext ? null : (replyToUserId ?? this.replyToUserId),
        replyToUsername: clearReplyContext
            ? null
            : (replyToUsername ?? this.replyToUsername),
        replyToContent: clearReplyContext
            ? null
            : (replyToContent ?? this.replyToContent),
        reactionCount: reactionCount ?? this.reactionCount,
        myReaction: clearMyReaction ? null : (myReaction ?? this.myReaction),
      );
}

/// One page of comments with a keyset cursor.
@immutable
class PostCommentsPage {
  const PostCommentsPage({
    required this.comments,
    required this.hasMore,
  });

  final List<PostComment> comments;
  final bool hasMore;
}
