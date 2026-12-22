// Cached read client for the `cached-reads` Edge Function.
// This replaces direct Supabase PostgREST calls for profile/group/feed reads
// with a server-side read-through cache backed by Upstash Redis.
// The client never holds Redis credentials; all cache logic runs in the Edge Function.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../providers/edge_client.dart';
import '../supabase.dart';

/// Result of a cached read operation.
class CachedReadResult<T> {
  const CachedReadResult({
    required this.data,
    required this.fromCache,
    this.nextCursor,
  });

  final T? data;
  final bool fromCache;
  final String? nextCursor;

  /// Creates a fallback result (not from cache).
  factory CachedReadResult.fallback(T? data, {String? nextCursor}) {
    return CachedReadResult(data: data, fromCache: false, nextCursor: nextCursor);
  }
}

/// Client for the `cached-reads` Edge Function.
///
/// On any Edge Function error (other than 404 for profiles) reads fall back to
/// the authoritative Supabase path instead of throwing, so a cache/function
/// outage never surfaces as an error to the caller.
class CachedReadsClient {
  CachedReadsClient({
    EdgeInvoker? invoker,
    Future<Map<String, dynamic>?> Function(String userId)? profileFallback,
  })  : _invoker = invoker ?? supabaseEdgeInvoke,
        _profileFallback = profileFallback ??
            ((String userId) async => (await Supa.getProfile(userId))?.toJson());

  final EdgeInvoker _invoker;

  /// Direct-Supabase read used when the Edge Function is unavailable.
  final Future<Map<String, dynamic>?> Function(String userId) _profileFallback;

  /// Fetches a profile by user ID.
  ///
  /// Tries the cached Edge Function first, then falls back to a direct Supabase
  /// read if the function errors or is unavailable. Returns [null] (not an
  /// exception) if the profile does not exist or could not be loaded, so a
  /// cache outage never surfaces as an error to the caller.
  ///
  /// [fromCache] is always `false` today: the Edge Function does not report
  /// whether it served from Redis, and a fallback is likewise non-cache.
  Future<CachedReadResult<Map<String, dynamic>?>> getProfile(String userId) async {
    try {
      final response = await _invoker(
        'cached-reads',
        {
          'action': 'getProfile',
          'userId': userId,
        },
      );
      // The Edge Function returns the profile object directly (not wrapped).
      final profile = response as Map<String, dynamic>?;
      if (profile == null) {
        return const CachedReadResult(data: null, fromCache: false);
      }
      return CachedReadResult(data: profile, fromCache: false);
    } on FunctionException catch (e) {
      if (e.status == 404) return const CachedReadResult(data: null, fromCache: false);
      // Edge Function unavailable/erroring (5xx, network, JWT, ...): degrade to
      // the authoritative Supabase read instead of failing the caller.
      debugPrint('cached-reads getProfile failed, falling back to Supabase: $e');
      return _fallbackProfile(userId);
    } catch (e) {
      debugPrint('cached-reads getProfile unexpected error, falling back: $e');
      return _fallbackProfile(userId);
    }
  }

  Future<CachedReadResult<Map<String, dynamic>?>> _fallbackProfile(
    String userId,
  ) async {
    try {
      final profile = await _profileFallback(userId);
      if (profile == null) {
        return const CachedReadResult(data: null, fromCache: false);
      }
      return CachedReadResult(data: profile, fromCache: false);
    } catch (e) {
      debugPrint('cached-reads getProfile Supabase fallback failed: $e');
      return const CachedReadResult(data: null, fromCache: false);
    }
  }

  /// Fetches a group by group ID.
  ///
  /// Tries the cached Edge Function first, then degrades to `null` on any error
  /// (the group's authoritative path remains `Groups.getGroup`, which uses the
  /// `get_group` RPC and its own local cache). A cache outage does not throw.
  Future<CachedReadResult<Map<String, dynamic>?>> getGroup(String groupId) async {
    try {
      final response = await _invoker(
        'cached-reads',
        {
          'action': 'getGroup',
          'groupId': groupId,
        },
      );
      final group = response as Map<String, dynamic>?;
      if (group == null) {
        return const CachedReadResult(data: null, fromCache: false);
      }
      return CachedReadResult(data: group, fromCache: false);
    } on FunctionException catch (e) {
      if (e.status == 404) return const CachedReadResult(data: null, fromCache: false);
      debugPrint('cached-reads getGroup failed: $e');
      return const CachedReadResult(data: null, fromCache: false);
    } catch (e) {
      debugPrint('cached-reads getGroup unexpected error: $e');
      return const CachedReadResult(data: null, fromCache: false);
    }
  }

  /// Fetches a feed page.
  ///
  /// Tries the cached Edge Function first, then returns an empty page (with a
  /// null cursor, so the caller knows there is nothing more) on any error.
  /// A cache outage never throws.
  ///
  /// [cursor] is the `created_at` of the last item (or "0" for first page).
  /// [limit] max items per page (max 50).
  Future<CachedReadResult<FeedPage>> getFeed({
    String cursor = '0',
    int limit = 20,
  }) async {
    try {
      final response = await _invoker(
        'cached-reads',
        {
          'action': 'getFeed',
          'cursor': cursor,
          'limit': limit,
        },
      );
      final posts = (response['posts'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      final nextCursor = response['next_cursor'] as String?;
      // fromCache is false: the Edge Function does not surface hit/miss to the
      // client, and the cached data is served identically from either source.
      return CachedReadResult(
        data: FeedPage(posts: posts, nextCursor: nextCursor),
        fromCache: false,
        nextCursor: nextCursor,
      );
    } on FunctionException catch (e) {
      debugPrint('cached-reads getFeed failed, returning empty page: $e');
      return CachedReadResult.fallback(
        FeedPage(posts: const [], nextCursor: null),
      );
    } catch (e) {
      debugPrint('cached-reads getFeed unexpected error, returning empty page: $e');
      return CachedReadResult.fallback(
        FeedPage(posts: const [], nextCursor: null),
      );
    }
  }

  /// Invalidates a profile cache entry. Fire-and-forget: a failure here must
  /// not affect the caller's update, and worst case the stale entry expires by
  /// TTL. Call after profile updates.
  Future<void> invalidateProfile(String userId) async {
    unawaited(_safeInvalidate(
      'profiles',
      'u:$userId',
      what: 'profile $userId',
    ));
  }

  /// Invalidates a group cache entry. Fire-and-forget; TTL bounds any stale
  /// window. Call after group membership/permission changes.
  Future<void> invalidateGroup(String groupId) async {
    unawaited(_safeInvalidate(
      'groups',
      'g:$groupId',
      what: 'group $groupId',
    ));
  }

  /// Invalidates a feed page cache entry. Fire-and-forget; TTL bounds any stale
  /// window. Call after post create/edit/delete/react for the affected cursor.
  Future<void> invalidateFeed(String cursor) async {
    unawaited(_safeInvalidate(
      'feed',
      'feed:$cursor:20',
      what: 'feed:$cursor',
    ));
  }

  Future<void> _safeInvalidate(
    String namespace,
    String token, {
    required String what,
  }) async {
    try {
      await _invoker(
        'cached-reads',
        {
          'action': 'invalidate',
          'namespace': namespace,
          'token': token,
        },
      );
    } catch (e) {
      // Invalidation is best-effort; the TTL is the backstop.
      debugPrint('cached-reads invalidate $what failed: $e');
    }
  }

  /// Checks cache health and metrics. Returns an empty map (never throws) if
  /// the Edge Function is unavailable, so a health check cannot crash a UI.
  Future<Map<String, dynamic>> health() async {
    try {
      final response = await _invoker('cached-reads', {'action': 'health'});
      return Map<String, dynamic>.from(response);
    } catch (e) {
      debugPrint('cached-reads health failed: $e');
      return <String, dynamic>{};
    }
  }
}

/// A page of feed posts.
class FeedPage {
  const FeedPage({required this.posts, this.nextCursor});

  final List<Map<String, dynamic>> posts;
  final String? nextCursor;

  bool get hasMore => nextCursor != null;
}
