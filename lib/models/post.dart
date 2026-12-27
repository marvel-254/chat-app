import 'package:flutter/foundation.dart';

/// The six BRO post reaction emojis. This set is the single source of truth
/// for the client and must stay in sync with the DB CHECK on
/// `post_reactions.emoji`. Uses explicit VS16 codepoints so rendering is
/// consistent across Android and web.
const List<String> kPostReactionEmojis = ['❤️', '😂', '🔥', '😮', '😢', '👏'];

/// Author snapshot embedded in feed rows (denormalised by the feed RPC).
@immutable
class PostAuthor {
  const PostAuthor({
    required this.id,
    required this.username,
    this.displayName,
    this.avatarUrl,
  });

  final String id;
  final String username;
  final String? displayName;
  final String? avatarUrl;

  factory PostAuthor.fromJson(Map<String, dynamic> json) => PostAuthor(
        id: json['id'] as String,
        username: json['username'] as String? ?? '',
        displayName: json['display_name'] as String?,
        avatarUrl: json['avatar_url'] as String?,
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
        width: json['width'] as int?,
        height: json['height'] as int?,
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
      }),
      media: mediaList,
      caption: json['caption'] as String?,
      imageDescription: json['image_description'] as String?,
      visibility: json['visibility'] as String? ?? 'everyone',
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: json['updated_at'] == null
          ? DateTime.parse(json['created_at'] as String)
          : DateTime.parse(json['updated_at'] as String),
      reactionCount: (json['reaction_count'] as num?)?.toInt() ?? 0,
      myReaction: json['my_reaction'] as String?,
      commentCount: (json['comment_count'] as num?)?.toInt() ?? 0,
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
          e.key as String: (e.value as num).toInt(),
    };
  }

  BroPost copyWith({
    String? caption,
    String? imageDescription,
    String? visibility,
    int? reactionCount,
    String? myReaction,
    bool clearMyReaction = false,
    int? commentCount,
    bool? viewerHasSaved,
    bool? isFollowing,
    bool? isHidden,
    Map<String, int>? reactionBreakdown,
  }) {
    return BroPost(
      id: id,
      userId: userId,
      author: author,
      media: media,
      caption: caption ?? this.caption,
      imageDescription: imageDescription ?? this.imageDescription,
      visibility: visibility ?? this.visibility,
      createdAt: createdAt,
      updatedAt: updatedAt,
      reactionCount: reactionCount ?? this.reactionCount,
      myReaction: clearMyReaction ? null : (myReaction ?? this.myReaction),
      commentCount: commentCount ?? this.commentCount,
      viewerHasSaved: viewerHasSaved ?? this.viewerHasSaved,
      isFollowing: isFollowing ?? this.isFollowing,
      isHidden: isHidden ?? this.isHidden,
      reactionBreakdown: reactionBreakdown ?? this.reactionBreakdown,
      savedAt: savedAt,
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
  });

  final String postId;
  final String userId;
  final String emoji;
  final DateTime createdAt;
  final String? username;
  final String? displayName;
  final String? avatarUrl;

  factory PostReactionEntry.fromJson(Map<String, dynamic> json) =>
      PostReactionEntry(
        postId: json['post_id'] as String,
        userId: json['user_id'] as String,
        emoji: json['emoji'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
        username: json['username'] as String?,
        displayName: json['display_name'] as String?,
        avatarUrl: json['avatar_url'] as String?,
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
        replyToUserId: json['reply_to_user_id'] as String?,
        replyToUsername: json['reply_to_username'] as String?,
        replyToContent: json['reply_to_content'] as String?,
        reactionCount: (json['reaction_count'] as num?)?.toInt() ?? 0,
        myReaction: json['my_reaction'] as String?,
      );

  PostComment copyWith({
    String? content,
    int? reactionCount,
    String? myReaction,
    bool clearMyReaction = false,
    String? replyToUserId,
    String? replyToUsername,
    String? replyToContent,
  }) =>
      PostComment(
        id: id,
        postId: postId,
        userId: userId,
        content: content ?? this.content,
        createdAt: createdAt,
        updatedAt: updatedAt,
        parentId: parentId,
        username: username,
        displayName: displayName,
        avatarUrl: avatarUrl,
        replyToUserId: replyToUserId,
        replyToUsername: replyToUsername,
        replyToContent: replyToContent,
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
