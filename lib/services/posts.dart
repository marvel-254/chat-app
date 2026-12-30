import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/post.dart';
import 'media_format.dart';
import 'supabase.dart';

/// BRO Posts data service.
///
/// Kept in its own file (like the status/group services) so the rest of the
/// app stays untouched. All reads go through the RPC layer in the migrations;
/// the database owns audience + one-reaction-per-user + rate-limit invariants.
abstract final class PostsApi {
  static SupabaseClient get _client => Supa.client;

  /// Canonical public web host used for shareable post links. Override at
  /// build time with `--dart-define=POSTS_SHARE_BASE_URL=...` for other envs.
  static const String shareBaseUrl = String.fromEnvironment(
    'POSTS_SHARE_BASE_URL',
    defaultValue: 'https://bro.omixsystems.store',
  );

  static const String deepLinkScheme = 'io.bro.chat';

  /// Stable, private-post-safe post URL. The URL contains only the post id;
  /// opening it still passes through Supabase RLS (`get_post`), so private
  /// posts are never exposed to anyone outside their audience.
  static String shareLink(String postId) => '$shareBaseUrl/app/posts/$postId';

  /// Native-app deep link used as an Android/iOS fallback.
  static String deepLink(String postId) => '$deepLinkScheme://post/$postId';

  /// Extracts a post id from a BRO share link, deep link or app path.
  /// Returns null for foreign URLs or malformed ids. Pure and unit-testable.
  static String? parsePostLink(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    final isBroHost =
        uri.scheme == deepLinkScheme ||
        uri.host == Uri.parse(shareBaseUrl).host ||
        uri.host == deepLinkScheme ||
        uri.host == 'bro.omixsystems.store' ||
        uri.host.isEmpty;
    if (!isBroHost) return null;
    int index;
    if (uri.scheme == deepLinkScheme) {
      // Custom scheme: `io.bro.chat://post/<uuid>` puts `post` in the HOST and
      // the id in the path, so the id is the first path segment.
      index = segments.isNotEmpty ? 0 : -1;
      if (index == -1) return null;
    } else if (segments.length >= 2 && segments[0] == 'app' &&
        (segments[1] == 'posts' || segments[1] == 'post')) {
      index = 2;
    } else if (segments.isNotEmpty &&
        (segments.first == 'posts' || segments.first == 'post')) {
      index = 1;
    } else {
      return null;
    }
    if (index >= segments.length) return null;
    return _uuid.hasMatch(segments[index]) ? segments[index] : null;
  }

  static final RegExp _uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  /// Memoizes signed URLs for post media paths so re-renders (and a feed
  /// rebuilding only the reacted card) don't mint a new signed URL each time.
  /// Signed URLs are authorization-bound to the requesting user, so the cache
  /// is keyed per user and cleared whenever the identity changes — otherwise
  /// one account's private-photo authorization could leak into another
  /// account's session. Entries store their expiry so long-lived sessions
  /// re-sign before the 1-hour signature lapses.
  static final Map<String, _CachedUrl> _mediaUrlCache = <String, _CachedUrl>{};
  static final Map<String, Future<String?>> _pendingMediaUrls =
      <String, Future<String?>>{};
  static String? _cacheUserId;
  static int _mediaUrlCacheGeneration = 0;

  static const int _mediaUrlTtlSeconds = 3600;
  static const int _mediaUrlRefreshMarginSeconds = 300;
  static const int _failedMediaUrlTtlSeconds = 60;

  /// Feed thumbnails use Supabase Storage image transformation (resized and
  /// compressed server-side) to avoid shipping full-resolution originals.
  /// Falls back to the untransformed signed URL if transformation is disabled.
  static const TransformOptions _thumbnailTransform = TransformOptions(
    width: 720,
    quality: 80,
  );

  static void clearMediaUrlCache() {
    _mediaUrlCache.clear();
    _pendingMediaUrls.clear();
    _cacheUserId = null;
    _mediaUrlCacheGeneration++;
  }

  static void ensureCacheUser(String? userId) {
    if (_cacheUserId != userId) {
      _mediaUrlCache.clear();
      _pendingMediaUrls.clear();
      _cacheUserId = userId;
      _mediaUrlCacheGeneration++;
    }
  }

  /// Resolves media paths to signed display URLs in order.
  ///
  /// Requests for different images run concurrently and duplicate paths share
  /// one in-flight request. A failed image resolves to null instead of
  /// preventing the other images in the post from rendering. Set [thumbnail]
  /// for feed/profile grids; detail views use full resolution.
  static Future<List<String?>> postMediaUrls(
    List<PostMedia> media, {
    bool thumbnail = true,
  }) async {
    final user = _currentUserId();
    ensureCacheUser(user);
    final generation = _mediaUrlCacheGeneration;
    return Future.wait(media.map((m) async {
      final key = '$user|${thumbnail ? 'thumb' : 'full'}:${m.path}';
      final cached = _mediaUrlCache[key];
      if (cached != null &&
          generation == _mediaUrlCacheGeneration &&
          _cacheUserId == user &&
          DateTime.now().isBefore(cached.expiresAt)) {
        return cached.url;
      }

      // The key already includes identity; generation checks below also prevent
      // an old account's request from populating the new account's cache.
      final pendingKey = key;
      final existing = _pendingMediaUrls[pendingKey];
      if (existing != null) {
        final url = await existing;
        return _currentUserId() == user && generation == _mediaUrlCacheGeneration
            ? url
            : null;
      }

      late Future<String?> request;
      request = Future<String?>.value().then((_) async {
        try {
          final url = await postMediaUrl(m.path, thumbnail: thumbnail);
          if (generation == _mediaUrlCacheGeneration &&
              _cacheUserId == user &&
              _currentUserId() == user) {
            _mediaUrlCache[key] = _CachedUrl(
              url,
              DateTime.now().add(Duration(
                seconds: url == null
                    ? _failedMediaUrlTtlSeconds
                    : _mediaUrlTtlSeconds - _mediaUrlRefreshMarginSeconds,
              )),
            );
          }
          return url;
        } catch (e) {
          debugPrint('postMediaUrls failed for ${m.path}: $e');
          if (generation == _mediaUrlCacheGeneration &&
              _cacheUserId == user &&
              _currentUserId() == user) {
            _mediaUrlCache[key] = _CachedUrl(
              null,
              DateTime.now().add(
                  const Duration(seconds: _failedMediaUrlTtlSeconds)),
            );
          }
          return null;
        }
      }).whenComplete(() {
        if (identical(_pendingMediaUrls[pendingKey], request)) {
          _pendingMediaUrls.remove(pendingKey);
        }
      });
      _pendingMediaUrls[pendingKey] = request;
      final url = await request;
      return _currentUserId() == user && generation == _mediaUrlCacheGeneration
          ? url
          : null;
    }));
  }

  /// Current account namespace for private-media caches; null when signed out.
  static String? get currentUserId => _currentUserId();

  static String? _currentUserId() {
    try {
      return Supa.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------------
  // Media
  // ------------------------------------------------------------------

  static const int maxMediaBytes = 10 * 1024 * 1024;
  static const int maxImagesPerPost = 10;

  /// Upload one image to the private `post-media` bucket. Returns the object
  /// path. Pass [retryController] to support cancellation of in-flight uploads.
  static Future<String> uploadPostImage(
    Uint8List bytes,
    String filename, {
    StorageRetryController? retryController,
  }) async {
    if (bytes.length > maxMediaBytes) {
      throw ArgumentError('Photos must be 10 MB or smaller.');
    }
    final me = _currentUserId();
    if (me == null) throw StateError('Not authenticated');
    // [filename] remains in the public signature for existing callers, but the
    // bytes are authoritative for both the object extension and stored MIME.
    final format = detectMediaFormat(bytes);
    if (format.kind != 'image' ||
        !const {'image/jpeg', 'image/png', 'image/webp'}.contains(
            format.contentType)) {
      throw ArgumentError('Choose a JPEG, PNG, or WebP photo.');
    }
    final objectPath = '$me/${const Uuid().v4()}${format.extension}';
    await _client.storage.from('post-media').uploadBinary(
          objectPath,
          bytes,
          fileOptions: FileOptions(
            upsert: false,
            cacheControl: '3600',
            contentType: format.contentType,
          ),
          retryController: retryController,
        );
    return objectPath;
  }

  /// Resolve a media object path to a time-limited signed URL (authorization
  /// checked by storage RLS at fetch time). Never accepts remote URLs.
  static Future<String?> postMediaUrl(
    String? mediaPath, {
    bool thumbnail = false,
  }) async {
    if (mediaPath == null || mediaPath.trim().isEmpty) return null;
    // Media must be a private-bucket object key. We never echo remote URLs:
    // the private bucket + owner-bound read policy is the trust model, and
    // echoing an absolute URL would let a post reference a foreign host and
    // leak the viewer's connection to it.
    if (mediaPath.startsWith('http://') ||
        mediaPath.startsWith('https://') ||
        RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(mediaPath)) {
      throw ArgumentError.value(
          mediaPath, 'mediaPath', 'Media must be a private-bucket path.');
    }
    try {
      return await _client.storage.from('post-media').createSignedUrl(
            mediaPath,
            _mediaUrlTtlSeconds,
            transform: thumbnail ? _thumbnailTransform : null,
          );
    } on StorageException catch (e) {
      if (!thumbnail) rethrow;
      // Image transformation may be disabled on a self-hosted/older Supabase
      // project: fall back to the original signed URL instead of breaking feeds.
      debugPrint('postMediaUrl transform unavailable, falling back: $e');
      return _client.storage
          .from('post-media')
          .createSignedUrl(mediaPath, _mediaUrlTtlSeconds);
    }
  }

  /// Best-effort cleanup of uploaded media; never throws. Callers delete the
  /// DB row first (a failed cleanup must not mask a successful delete).
  static Future<void> deletePostMedia(List<PostMedia> media) async {
    for (final m in media) {
      if (m.path.startsWith('http')) continue;
      try {
        await _client.storage.from('post-media').remove([m.path]);
      } catch (e) {
        debugPrint('deletePostMedia cleanup failed for ${m.path}: $e');
      }
    }
  }

  // ------------------------------------------------------------------
  // CRUD
  // ------------------------------------------------------------------

  /// Create a post. `media` must be non-empty. Returns the new post id.
  static Future<String> createPost({
    required List<PostMedia> media,
    String? caption,
    String? imageDescription,
    String visibility = 'everyone',
  }) async {
    final me = _currentUserId();
    if (me == null) throw StateError('Not authenticated');
    if (media.isEmpty) {
      throw ArgumentError('Add at least one photo.');
    }
    if (media.length > maxImagesPerPost) {
      throw ArgumentError('You can attach up to $maxImagesPerPost photos.');
    }
    for (final m in media) {
      if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(m.path)) {
        throw ArgumentError.value(
            m.path, 'media.path', 'Photos must be uploaded locally first.');
      }
    }
    final captionTrimmed = caption?.trim();
    if (captionTrimmed != null && captionTrimmed.length > 2200) {
      throw ArgumentError('Captions are limited to 2200 characters.');
    }
    final payload = <String, dynamic>{
      'user_id': me,
      'media': [for (final m in media) m.toJson()],
      'visibility': visibility,
    };
    final description = imageDescription?.trim();
    if (captionTrimmed != null && captionTrimmed.isNotEmpty) {
      payload['caption'] = captionTrimmed;
    }
    if (description != null && description.isNotEmpty) {
      payload['image_description'] = description;
    }
    final row = await _client
        .from('posts')
        .insert(payload)
        .select('id')
        .single();
    return row['id'] as String;
  }

  /// Edit caption, alt text or visibility of an owned post. The database RLS
  /// enforces ownership; a `null` caption clears it.
  static Future<void> updatePost(
    String postId, {
    String? caption,
    String? imageDescription,
    String? visibility,
    bool clearCaption = false,
    bool clearImageDescription = false,
  }) async {
    final payload = <String, dynamic>{
      if (clearCaption || caption != null) 'caption': caption?.trim(),
      if (clearImageDescription || imageDescription != null)
        'image_description': imageDescription?.trim(),
      if (visibility != null) 'visibility': visibility,
    };
    if (payload.isEmpty) return;
    await _client.from('posts').update(payload).eq('id', postId);
  }

  /// Delete a post and, best-effort, its storage objects. RLS restricts to
  /// the owner. Fails closed on shared-media reference checks.
  static Future<void> deletePost(BroPost post) async {
    final stillReferenced = await _mediaStillReferencedByOtherPosts(post);
    if (stillReferenced == null) {
      // Couldn't verify references; do not risk deleting shared media.
      await _client.from('posts').delete().eq('id', post.id);
      return;
    }
    await _client.from('posts').delete().eq('id', post.id);
    final removable = <PostMedia>[
      for (final m in post.media)
        if (!stillReferenced.contains(m.path)) m,
    ];
    await deletePostMedia(removable);
  }

  static Future<Set<String>?> _mediaStillReferencedByOtherPosts(
    BroPost post,
  ) async {
    try {
      final referenced = <String>{};
      const pageSize = 1000;
      var from = 0;
      while (true) {
        final rows = await _client
            .from('posts')
            .select('media')
            .eq('user_id', post.userId)
            .neq('id', post.id)
            .range(from, from + pageSize - 1);
        if (rows.isEmpty) break;
        for (final row in rows) {
          final media =
              (row['media'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
          for (final m in media) {
            final p = m['path']?.toString();
            if (p != null && p.isNotEmpty) referenced.add(p);
          }
        }
        if (rows.length < pageSize) break;
        from += pageSize;
      }
      return referenced;
    } catch (_) {
      return null; // inconclusive -> caller fails closed
    }
  }

  // ------------------------------------------------------------------
  // Feed reads (RPC-backed, cursor pagination)
  // ------------------------------------------------------------------

  /// First page of the home feed (or a specific user's posts when [forUserId]
  /// is set). [mode] supports 'all', 'following', 'for_you'.
  static Future<PostsPage> fetchFeed({
    int limit = 20,
    DateTime? before,
    String? beforeId,
    int? beforeScore,
    String? forUserId,
    String mode = 'all',
  }) async {
    final viewer = _currentUserId();
    if (viewer == null) throw StateError('Not authenticated');
    dynamic res;
    try {
      res = await _client.rpc('get_posts_feed_page', params: {
        'p_viewer': viewer,
        'p_limit': limit.clamp(1, 100),
        'p_before': before?.toUtc().toIso8601String(),
        'p_for_user': forUserId,
        'p_mode': mode,
        'p_before_score': beforeScore,
        'p_before_id': beforeId,
      });
    } on PostgrestException catch (e) {
      // Keep older backends usable during a rolling migration. New clients
      // always supply the composite cursor when the page RPC is available.
      if (e.code != 'PGRST202') rethrow;
      res = await _client.rpc('get_posts_feed', params: {
        'p_viewer': viewer,
        'p_limit': limit.clamp(1, 100),
        'p_before': before?.toUtc().toIso8601String(),
        'p_for_user': forUserId,
        'p_mode': mode,
      });
    }
    final rows = (res as List? ?? [])
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
    final posts = (await _attachPostAuthorConfigs(rows))
        .map(BroPost.fromJson)
        .toList();
    return PostsPage(
      posts: posts,
      hasMore: posts.length == limit.clamp(1, 100),
    );
  }

  /// Single post (detail view / deep link).
  static Future<BroPost?> fetchPost(String postId) async {
    final viewer = _currentUserId();
    if (viewer == null) throw StateError('Not authenticated');
    try {
      final res = await _client
          .rpc('get_post', params: {'p_post_id': postId, 'p_viewer': viewer});
      if (res is! List || res.isEmpty) return null;
      final row = Map<String, dynamic>.from(res.first as Map);
      final enriched = await _attachPostAuthorConfigs([row]);
      return BroPost.fromJson(enriched.single);
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST116' || e.code == 'PGRST204') return null;
      rethrow;
    }
  }

  /// Saved posts (bookmarks) for the current user.
  static Future<PostsPage> fetchSaved({
    int limit = 20,
    DateTime? before,
    String? beforeId,
  }) async {
    final viewer = _currentUserId();
    if (viewer == null) throw StateError('Not authenticated');
    dynamic res;
    try {
      res = await _client.rpc('get_saved_posts_page', params: {
        'p_viewer': viewer,
        'p_limit': limit.clamp(1, 100),
        'p_before': before?.toUtc().toIso8601String(),
        'p_before_id': beforeId,
      });
    } on PostgrestException catch (e) {
      if (e.code != 'PGRST202') rethrow;
      res = await _client.rpc('get_saved_posts', params: {
        'p_viewer': viewer,
        'p_limit': limit.clamp(1, 100),
        'p_before': before?.toUtc().toIso8601String(),
      });
    }
    final rows = (res as List? ?? [])
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
    final posts = (await _attachPostAuthorConfigs(rows))
        .map(BroPost.fromJson)
        .toList();
    return PostsPage(
      posts: posts,
      hasMore: posts.length == limit.clamp(1, 100),
    );
  }

  /// Trending public posts for the desktop discovery rail.
  static Future<List<BroPost>> fetchTrending({int limit = 6}) async {
    final viewer = _currentUserId();
    if (viewer == null) return const <BroPost>[];
    try {
      final res =
          await _client.rpc('get_trending_posts', params: {
        'p_viewer': viewer,
        'p_limit': limit,
      });
      final rows = (res as List? ?? [])
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList();
      return (await _attachPostAuthorConfigs(rows))
          .map(BroPost.fromJson)
          .toList();
    } catch (e) {
      debugPrint('fetchTrending failed: $e');
      return const <BroPost>[];
    }
  }

  /// Add an optional digital-avatar config to rows that already carry a
  /// denormalized author snapshot. The query uses visible_profiles so the
  /// existing photo/digital privacy masking remains authoritative.
  static Future<List<Map<String, dynamic>>> _attachPostAuthorConfigs(
    List<Map<String, dynamic>> rows,
  ) =>
      _attachProfileConfigs(
        rows,
        userKey: 'user_id',
        configKey: 'author_avatar_config',
      );

  static Future<List<Map<String, dynamic>>> _attachProfileConfigs(
    List<Map<String, dynamic>> rows, {
    required String userKey,
    required String configKey,
  }) async {
    if (rows.isEmpty) return rows;
    final ids = rows
        .map((row) => row[userKey])
        .whereType<String>()
        .toSet()
        .toList();
    if (ids.isEmpty) return rows;
    try {
      final profileRows = await _client
          .from('visible_profiles')
          .select('id,avatar_config')
          .filter('id', 'in', ids);
      final configs = <String, dynamic>{};
      for (final raw in profileRows) {
        final profile = Map<String, dynamic>.from(raw as Map);
        configs[profile['id'] as String] = profile['avatar_config'];
      }
      return [
        for (final row in rows)
          if (row[userKey] is String && configs.containsKey(row[userKey]))
            {...row, configKey: configs[row[userKey]]}
          else
            row,
      ];
    } catch (_) {
      // Author snapshots and post content remain usable without this optional
      // decoration; a profile read must not make the feed fail.
      return rows;
    }
  }

  // ------------------------------------------------------------------
  // Reactions (one per user per post — optimistic with DB authority)
  // ------------------------------------------------------------------

  static Future<String?> setReaction(String postId, String? emoji) async {
    final me = _currentUserId();
    if (me == null) throw StateError('Not authenticated');
    if (emoji != null && !kPostReactionEmojis.contains(emoji)) {
      throw ArgumentError('Unsupported reaction.');
    }
    final res = await _client.rpc(
      'set_post_reaction',
      params: {'p_post_id': postId, 'p_emoji': emoji},
    );
    return res as String?;
  }

  static Future<void> removeReaction(String postId) async {
    final me = _currentUserId();
    if (me == null) return;
    await _client.rpc('delete_post_reaction', params: {'p_post_id': postId});
  }

  static Future<List<PostReactionEntry>> reactionsFor(String postId) async {
    final viewer = _currentUserId();
    if (viewer == null) return const <PostReactionEntry>[];
    try {
      final result = await _client.rpc('get_post_reactions', params: {
        'p_post_id': postId,
        'p_viewer': viewer,
      });
      final rows = result is List ? result : const <dynamic>[];
      return [
        for (final raw in rows)
          PostReactionEntry.fromJson(Map<String, dynamic>.from(raw as Map)),
      ];
    } on PostgrestException catch (e) {
      // During a rolling deploy the older table-only read remains a safe
      // fallback; it never uses the unsupported profile relationship embed.
      final missingRpc = e.code == 'PGRST202' ||
          e.message.toLowerCase().contains('could not find the function');
      if (!missingRpc) rethrow;
      final rows = await _client
          .from('post_reactions')
          .select('post_id,user_id,emoji,created_at')
          .eq('post_id', postId)
          .order('created_at');
      final maps = (rows as List)
          .map((raw) => Map<String, dynamic>.from(raw as Map))
          .toList();
      final enriched =
          await _attachProfileConfigs(maps, userKey: 'user_id', configKey: 'avatar_config');
      return enriched.map(PostReactionEntry.fromJson).toList();
    }
  }

  /// Toggle/set a reaction on a single comment.
  static Future<String?> setCommentReaction(String commentId, String? emoji) async {
    final me = _currentUserId();
    if (me == null) throw StateError('Not authenticated');
    if (emoji != null && !kPostReactionEmojis.contains(emoji)) {
      throw ArgumentError('Unsupported reaction.');
    }
    final res = await _client.rpc(
      'set_post_comment_reaction',
      params: {'p_comment_id': commentId, 'p_emoji': emoji},
    );
    return res as String?;
  }

  // ------------------------------------------------------------------
  // Comments (cursor-paginated RPC, threaded, editable)
  // ------------------------------------------------------------------

  static Future<PostComment> addComment({
    required String postId,
    required String content,
    String? parentId,
    /// Stable id for one logical submit operation. The comments sheet keeps
    /// this value across retries so a lost response cannot create a duplicate.
    String? clientId,
  }) async {
    if (_currentUserId() == null) throw StateError('Not authenticated');
    final trimmed = content.trim();
    if (trimmed.isEmpty || trimmed.length > 1000) {
      throw ArgumentError('Comments must be between 1 and 1000 characters.');
    }
    final result = await _client.rpc('add_post_comment', params: {
      'p_post_id': postId,
      'p_content': trimmed,
      'p_parent_id': parentId,
      'p_client_id': clientId ?? const Uuid().v4(),
    });
    return PostComment.fromJson(_singleRpcRow(result));
  }

  /// Keyset-paginated comments for a post with reply context + reactions.
  static Future<PostCommentsPage> fetchCommentsPage(
    String postId, {
    int limit = 30,
    DateTime? before,
    String? beforeId,
  }) async {
    final viewer = _currentUserId();
    if (viewer == null) throw StateError('Not authenticated');
    final res = await _client.rpc('get_post_comments', params: {
      'p_post_id': postId,
      'p_viewer': viewer,
      'p_limit': limit.clamp(1, 100),
      'p_before': before?.toUtc().toIso8601String(),
      'p_before_id': beforeId,
    });
    final rows = (res as List? ?? [])
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
    final comments = (await _attachCommentProfiles(rows))
        .map(PostComment.fromJson)
        .toList();
    return PostCommentsPage(
      comments: comments,
      hasMore: comments.length == limit.clamp(1, 100),
    );
  }

  /// Legacy single-page fetch kept for injectable test hooks.
  static Future<List<PostComment>> fetchComments(String postId,
      {int limit = 50, DateTime? before}) async {
    var q = _client.from('post_comments').select('*').eq('post_id', postId);
    if (before != null) {
      q = q.lt('created_at', before.toUtc().toIso8601String());
    }
    final rows = await q.order('created_at').limit(limit.clamp(1, 200));
    final comments = (rows as List)
        .map((raw) => Map<String, dynamic>.from(raw as Map))
        .toList();
    final enriched = await _attachCommentProfiles(comments);
    return enriched.map(PostComment.fromJson).toList();
  }

  static Future<PostComment> editComment(String commentId, String content) async {
    if (_currentUserId() == null) throw StateError('Not authenticated');
    final trimmed = content.trim();
    if (trimmed.isEmpty || trimmed.length > 1000) {
      throw ArgumentError('Comments must be between 1 and 1000 characters.');
    }
    final result = await _client.rpc('update_post_comment', params: {
      'p_comment_id': commentId,
      'p_content': trimmed,
    });
    return PostComment.fromJson(_singleRpcRow(result));
  }

  static Future<void> deleteComment(String commentId) async {
    await _client.from('post_comments').delete().eq('id', commentId);
  }

  static Map<String, dynamic> _singleRpcRow(dynamic result) {
    final row = result is List
        ? (result.isEmpty ? null : result.first)
        : result;
    if (row is! Map) {
      throw StateError('The comment could not be loaded after saving.');
    }
    return Map<String, dynamic>.from(row);
  }

  /// Enrich legacy comment rows without asking PostgREST to embed a view whose
  /// foreign key is not declared. A profile lookup failure must not hide the
  /// comments themselves; the model already has safe fallback labels.
  static Future<List<Map<String, dynamic>>> _attachCommentProfiles(
    List<Map<String, dynamic>> rows,
  ) async {
    if (rows.isEmpty) return rows;
    final ids = rows
        .map((row) => row['user_id'])
        .whereType<String>()
        .toSet()
        .toList();
    if (ids.isEmpty) return rows;
    try {
      final profileRows = await _client
          .from('visible_profiles')
          .select('id,username,display_name,avatar_url,avatar_config')
          .filter('id', 'in', ids);
      final profiles = <String, Map<String, dynamic>>{};
      for (final raw in profileRows) {
        final profile = Map<String, dynamic>.from(raw as Map);
        profiles[profile['id'] as String] = profile;
      }
      return [
        for (final row in rows)
          _joinCommentProfile({
            ...row,
            'profiles': profiles[row['user_id']],
          }),
      ];
    } catch (_) {
      return rows;
    }
  }

  static Map<String, dynamic> _joinCommentProfile(dynamic raw) {
    final row = Map<String, dynamic>.from(raw as Map);
    final profile = row['profiles'];
    final author = profile is Map ? Map<String, dynamic>.from(profile) : null;
    if (author != null) {
      row['username'] = author['username'];
      row['display_name'] = author['display_name'];
      row['avatar_url'] = author['avatar_url'];
      row['avatar_config'] = author['avatar_config'];
    }
    return row;
  }

  // ------------------------------------------------------------------
  // Saves, hides, reports
  // ------------------------------------------------------------------

  static Future<bool> isSaved(String postId) async {
    final me = _currentUserId();
    if (me == null) return false;
    final row = await _client
        .from('post_saves')
        .select('id')
        .eq('post_id', postId)
        .eq('user_id', me)
        .maybeSingle();
    return row != null;
  }

  static Future<bool> toggleSave(String postId, bool save) async {
    final me = _currentUserId();
    if (me == null) throw StateError('Not authenticated');
    if (save) {
      await _client.from('post_saves').upsert({
        'post_id': postId,
        'user_id': me,
      }, onConflict: 'post_id,user_id');
      return true;
    }
    await _client
        .from('post_saves')
        .delete()
        .eq('post_id', postId)
        .eq('user_id', me);
    return false;
  }

  static Future<void> hidePost(String postId) async {
    final me = _currentUserId();
    if (me == null) throw StateError('Not authenticated');
    await _client.from('post_hides').upsert({
      'post_id': postId,
      'user_id': me,
    }, onConflict: 'post_id,user_id', ignoreDuplicates: true);
  }

  static Future<void> unhidePost(String postId) async {
    final me = _currentUserId();
    if (me == null) return;
    await _client
        .from('post_hides')
        .delete()
        .eq('post_id', postId)
        .eq('user_id', me);
  }

  /// Files a content report against the post's author using the existing
  /// `user_reports` table. Never exposes service-role credentials.
  static Future<void> reportPost({
    required String postId,
    required String reportedUserId,
    required String reason,
    String? details,
  }) async {
    final me = _currentUserId();
    if (me == null) throw StateError('Not authenticated');
    if (me == reportedUserId) {
      throw ArgumentError('You cannot report your own post.');
    }
    await _client.from('user_reports').insert({
      'reporter_id': me,
      'reported_id': reportedUserId,
      'reason': 'post: $reason (${shareLink(postId)})',
      if (details != null && details.trim().isNotEmpty)
        'details': details.trim(),
    });
  }
}

class _CachedUrl {
  const _CachedUrl(this.url, this.expiresAt);

  final String? url;
  final DateTime expiresAt;
}
