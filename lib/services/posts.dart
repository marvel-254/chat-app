import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/post.dart';
import 'supabase.dart';

/// BRO Posts data service.
///
/// Kept in its own file (like the status/group services) so the rest of the
/// app stays untouched. All reads go through the RPC layer in the migration;
/// the database owns audience + one-reaction-per-user invariants.
abstract final class PostsApi {
  static SupabaseClient get _client => Supa.client;

  /// Memoizes signed URLs for post media paths so re-renders (and a feed
  /// rebuilding only the reacted card) don't mint a new signed URL each time.
  /// Signed URLs are authorization-bound to the requesting user, so the cache
  /// is keyed per user and cleared whenever the identity changes — otherwise
  /// one account's private-photo authorization could leak into another
  /// account's session. Also cleared by [clearMediaUrlCache].
  /// Signed URLs are authorization-bound to the requesting user, and a signing
  /// request that starts under one user must never land in the cache for a
  /// later, different user (the auth can change while the request is in flight).
  /// We therefore key entries by user, re-validate the owner on write, and store
  /// the URL alongside its expiry so a long-lived session re-signs before the
  /// 1-hour signature lapses instead of serving a dead URL.
  static final Map<String, _CachedUrl> _mediaUrlCache = <String, _CachedUrl>{};
  static String? _cacheUserId;

  /// Signed URL + the absolute time it stops being valid (mint time + TTL).
  static const int _mediaUrlTtlSeconds = 3600;

  static void clearMediaUrlCache() {
    _mediaUrlCache.clear();
    _cacheUserId = null;
  }

  /// Invalidates the media-URL cache when the signed-in user changes, so a
  /// cached signed URL can never be served to a different account.
  static void _ensureCacheUser(String? userId) {
    if (_cacheUserId != userId) {
      _mediaUrlCache.clear();
      _cacheUserId = userId;
    }
  }

  /// Resolves one or more media paths to signed display URLs, in order.
  static Future<List<String?>> postMediaUrls(List<PostMedia> media) async {
    final user = _currentUserId();
    _ensureCacheUser(user);
    final out = <String?>[];
    for (final m in media) {
      final cached = _mediaUrlCache[m.path];
      final expired = cached == null ||
          DateTime.now().isAfter(cached.expiresAt) ||
          _cacheUserId != user;
      if (!expired) {
        out.add(cached.url);
        continue;
      }
      final url = await postMediaUrl(m.path);
      if (url == null) {
        out.add(null);
        continue;
      }
      // If the signed-in user changed while this request was in flight, drop
      // the result instead of caching it under the new identity.
      if (_currentUserId() != user) continue;
      _mediaUrlCache[m.path] = _CachedUrl(
        url,
        DateTime.now().add(const Duration(seconds: _mediaUrlTtlSeconds)),
      );
      out.add(url);
    }
    return out;
  }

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
  /// path. Client enforces the 10 MB cap; the bucket also enforces it.
  static Future<String> uploadPostImage(Uint8List bytes, String filename) async {
    if (bytes.length > maxMediaBytes) {
      throw ArgumentError('Photos must be 10 MB or smaller.');
    }
    final me = _currentUserId();
    if (me == null) throw StateError('Not authenticated');
    final extension = path.extension(filename).toLowerCase();
    final contentType = switch (extension) {
      '.jpg' || '.jpeg' => 'image/jpeg',
      '.png' => 'image/png',
      '.webp' => 'image/webp',
      _ => throw ArgumentError('Choose a JPEG, PNG, or WebP photo.'),
    };
    final objectPath = '$me/${const Uuid().v4()}$extension';
    await _client.storage.from('post-media').uploadBinary(
          objectPath,
          bytes,
          fileOptions: FileOptions(
            upsert: false,
            cacheControl: '3600',
            contentType: contentType,
          ),
        );
    return objectPath;
  }

  /// Resolve a media object path to a time-limited signed URL (authorization
  /// checked by storage RLS at fetch time).
  static Future<String?> postMediaUrl(String? mediaPath) async {
    if (mediaPath == null || mediaPath.trim().isEmpty) return null;
    // Media must be a private-bucket object key. We never echo remote URLs:
    // the private bucket + owner-bound read policy is the trust model, and
    // echoing an absolute URL would let a post reference a foreign host and
    // leak the viewer's connection to it (see posts_media_private_keys).
    if (mediaPath.startsWith('http://') ||
        mediaPath.startsWith('https://') ||
        RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(mediaPath)) {
      throw ArgumentError.value(
          mediaPath, 'mediaPath', 'Media must be a private-bucket path.');
    }
    return _client.storage.from('post-media').createSignedUrl(mediaPath, 3600);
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
    // Media paths must be private-bucket keys, not remote URLs — the DB also
    // enforces this (posts_media_private_keys), but fail fast with a clear
    // message so the composer can show it inline.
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

  /// Delete a post and, best-effort, its storage objects. RLS restricts to
  /// the owner.
  static Future<void> deletePost(BroPost post) async {
    // Before removing this post's media objects, verify they are not still
    // referenced by another live post (the DB doesn't enforce exclusive media
    // references, and createPost can reuse keys). Deleting a shared object
    // would break the other post's images.
    //
    // FAIL CLOSED: only delete media when the reference check completes
    // successfully. If the lookup errors or is inconclusive, we skip storage
    // cleanup entirely and leave the objects for a safe orphan sweep — better
    // an orphan than a broken image on another post.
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

  /// Paths among [post.media] still referenced by a different post of the same
  /// author (i.e. must not be deleted with this post). Returns null when the
  /// lookup failed or was truncated, so callers can fail closed.
  static Future<Set<String>?> _mediaStillReferencedByOtherPosts(
    BroPost post,
  ) async {
    try {
      final referenced = <String>{};
      // Paginate to avoid the API row cap silently missing references.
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
  /// is set). Returns the page plus whether older posts exist.
  static Future<PostsPage> fetchFeed({
    int limit = 20,
    DateTime? before,
    String? forUserId,
  }) async {
    final viewer = _currentUserId();
    if (viewer == null) throw StateError('Not authenticated');
    final res = await _client.rpc('get_posts_feed', params: {
      'p_viewer': viewer,
      'p_limit': limit.clamp(1, 100),
      'p_before': before?.toUtc().toIso8601String(),
      'p_for_user': forUserId,
    });
    final rows = (res as List? ?? []);
    final posts = rows
        .map((r) => BroPost.fromJson(Map<String, dynamic>.from(r as Map)))
        .toList();
    return PostsPage(posts: posts, hasMore: posts.length == limit);
  }

  /// Single post (detail view / deep link).
  static Future<BroPost?> fetchPost(String postId) async {
    final viewer = _currentUserId();
    if (viewer == null) throw StateError('Not authenticated');
    try {
      final res = await _client
          .rpc('get_post', params: {'p_post_id': postId, 'p_viewer': viewer});
      if (res is! List || res.isEmpty) return null;
      return BroPost.fromJson(Map<String, dynamic>.from(res.first as Map));
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST116' || e.code == 'PGRST204') return null;
      rethrow;
    }
  }

  /// Saved posts (bookmarks) for the current user.
  static Future<PostsPage> fetchSaved({
    int limit = 20,
    DateTime? before,
  }) async {
    final viewer = _currentUserId();
    if (viewer == null) throw StateError('Not authenticated');
    final res = await _client.rpc('get_saved_posts', params: {
      'p_viewer': viewer,
      'p_limit': limit.clamp(1, 100),
      'p_before': before?.toUtc().toIso8601String(),
    });
    final rows = (res as List? ?? []);
    final posts = rows
        .map((r) => BroPost.fromJson(Map<String, dynamic>.from(r as Map)))
        .toList();
    return PostsPage(posts: posts, hasMore: posts.length == limit);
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
      return (res as List? ?? [])
          .map((r) => BroPost.fromJson(Map<String, dynamic>.from(r as Map)))
          .toList();
    } catch (e) {
      debugPrint('fetchTrending failed: $e');
      return const <BroPost>[];
    }
  }

  // ------------------------------------------------------------------
  // Reactions (one per user per post — optimistic with DB authority)
  // ------------------------------------------------------------------

  /// Set (or change) the current user's reaction on [postId]. Passing null
  /// removes it. Returns the resolved emoji (or null when removed).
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

  /// Remove the current user's reaction (no-op server-side if none).
  static Future<void> removeReaction(String postId) async {
    final me = _currentUserId();
    if (me == null) return;
    await _client.rpc('delete_post_reaction', params: {'p_post_id': postId});
  }

  /// Reaction rows (with author snapshots) for the summary sheet.
  static Future<List<PostReactionEntry>> reactionsFor(String postId) async {
    final me = _currentUserId();
    if (me == null) return const <PostReactionEntry>[];
    final rows = await _client
        .from('post_reactions')
        .select(
            'post_id,user_id,emoji,created_at,profiles:visible_profiles!inner(username,display_name,avatar_url)')
        .eq('post_id', postId)
        .order('created_at');
    final entries = <PostReactionEntry>[];
    for (final raw in rows) {
      final row = Map<String, dynamic>.from(raw as Map);
      final profile = row['profiles'];
      final author = profile is Map ? Map<String, dynamic>.from(profile) : null;
      row['username'] = author?['username'];
      row['display_name'] = author?['display_name'];
      row['avatar_url'] = author?['avatar_url'];
      entries.add(PostReactionEntry.fromJson(row));
    }
    return entries;
  }

  /// Live reaction stream for a post (detail view counts/state).
  static Stream<List<PostReactionEntry>> watchReactions(String postId) {
    return _client
        .from('post_reactions')
        .stream(primaryKey: ['id'])
        .eq('post_id', postId)
        .asyncMap((rows) async {
      final userIds = rows
          .map((r) => r['user_id'] as String)
          .toSet()
          .toList();
      var profiles = <String, Map<String, dynamic>>{};
      if (userIds.isNotEmpty) {
        try {
          final profs = await _client
              .from('visible_profiles')
              .select('id,username,display_name,avatar_url')
              .filter('id', 'in', userIds);
          for (final p in profs) {
            profiles[p['id'] as String] = p;
          }
        } catch (_) {}
      }
      return rows.map((r) {
        final row = Map<String, dynamic>.from(r);
        final author = profiles[row['user_id']];
        row['username'] = author?['username'];
        row['display_name'] = author?['display_name'];
        row['avatar_url'] = author?['avatar_url'];
        return PostReactionEntry.fromJson(row);
      }).toList();
    });
  }

  // ------------------------------------------------------------------
  // Comments
  // ------------------------------------------------------------------

  static Future<PostComment> addComment({
    required String postId,
    required String content,
    String? parentId,
  }) async {
    final me = _currentUserId();
    if (me == null) throw StateError('Not authenticated');
    final trimmed = content.trim();
    if (trimmed.isEmpty || trimmed.length > 1000) {
      throw ArgumentError('Comments must be between 1 and 1000 characters.');
    }
    final row = await _client
        .from('post_comments')
        .insert({
          'post_id': postId,
          'user_id': me,
          'content': trimmed,
          if (parentId != null) 'parent_id': parentId,
        })
        .select(
            '*,profiles:visible_profiles!inner(username,display_name,avatar_url)')
        .single();
    return PostComment.fromJson(_joinCommentProfile(row));
  }

  static Future<List<PostComment>> fetchComments(String postId,
      {int limit = 50, DateTime? before}) async {
    // Build the filter chain before the terminal transforms (order/limit),
    // because `.order()` narrows the builder to a transform type that no
    // longer exposes `.eq`/`.lt`.
    var q = _client
        .from('post_comments')
        .select(
            '*,profiles:visible_profiles!inner(username,display_name,avatar_url)')
        .eq('post_id', postId);
    if (before != null) {
      q = q.lt('created_at', before.toUtc().toIso8601String());
    }
    final rows = await q.order('created_at').limit(limit.clamp(1, 200));
    return (rows as List)
        .map((r) => PostComment.fromJson(_joinCommentProfile(r)))
        .toList();
  }

  static Future<void> deleteComment(String commentId) async {
    await _client.from('post_comments').delete().eq('id', commentId);
  }

  /// Live stream of comments for a post (detail view).
  static Stream<List<PostComment>> watchComments(String postId) {
    return _client
        .from('post_comments')
        .stream(primaryKey: ['id'])
        .eq('post_id', postId)
        .asyncMap((rows) async {
      final userIds =
          rows.map((r) => r['user_id'] as String).toSet().toList();
      var profiles = <String, Map<String, dynamic>>{};
      if (userIds.isNotEmpty) {
        try {
          final profs = await _client
              .from('visible_profiles')
              .select('id,username,display_name,avatar_url')
              .filter('id', 'in', userIds);
          for (final p in profs) {
            profiles[p['id'] as String] = p;
          }
        } catch (_) {}
      }
      final enriched = <Map<String, dynamic>>[];
      for (final r in rows) {
        final row = Map<String, dynamic>.from(r);
        final author = profiles[row['user_id']];
        row['username'] = author?['username'];
        row['display_name'] = author?['display_name'];
        row['avatar_url'] = author?['avatar_url'];
        enriched.add(row);
      }
      return enriched
          .map((row) => PostComment.fromJson(row))
          .toList();
    });
  }

  static Map<String, dynamic> _joinCommentProfile(dynamic raw) {
    final row = Map<String, dynamic>.from(raw as Map);
    final profile = row['profiles'];
    final author = profile is Map ? Map<String, dynamic>.from(profile) : null;
    row['username'] = author?['username'];
    row['display_name'] = author?['display_name'];
    row['avatar_url'] = author?['avatar_url'];
    return row;
  }

  // ------------------------------------------------------------------
  // Saves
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
}

/// A cached signed media URL together with the absolute time it expires, so the
/// feed can refresh before the signature lapses.
class _CachedUrl {
  const _CachedUrl(this.url, this.expiresAt);

  final String url;
  final DateTime expiresAt;
}
