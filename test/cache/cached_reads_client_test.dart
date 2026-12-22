import 'dart:async';

import 'package:bro_chat/services/cache/cached_reads_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, dynamic> _fnError(String reason, int status) => throw FunctionException(
      status: status,
      reasonPhrase: reason,
      details: {},
    );

void main() {
  group('CachedReadsClient.getProfile', () {
    test('succeeds from the Edge Function', () async {
      final client = CachedReadsClient(
        invoker: (name, body) async => {
          'id': 'u1',
          'username': 'bro',
          'display_name': 'Bro',
          'avatar_url': 'https://x/a.png',
        },
      );

      final result = await client.getProfile('u1');

      expect(result.data, isNotNull);
      expect(result.data!['username'], 'bro');
      expect(result.fromCache, isFalse);
    });

    test('404 becomes null without falling back', () async {
      var fallbackCalled = false;
      final client = CachedReadsClient(
        invoker: (name, body) async => _fnError('not found', 404),
        profileFallback: (id) async {
          fallbackCalled = true;
          return {'id': id, 'username': 'should-not-be-used'};
        },
      );

      final result = await client.getProfile('u1');
      expect(result.data, isNull);
      expect(fallbackCalled, isFalse);
    });

    test('5xx falls back to the Supabase profile read', () async {
      final client = CachedReadsClient(
        invoker: (name, body) async => _fnError('down', 500),
        profileFallback: (id) async => {
          'id': id,
          'username': 'fallback',
          'display_name': null,
        },
      );

      final result = await client.getProfile('u1');

      expect(result.data, isNotNull);
      expect(result.data!['username'], 'fallback');
      expect(result.fromCache, isFalse);
    });

    test('non-FunctionException error also falls back', () async {
      final client = CachedReadsClient(
        invoker: (name, body) async => throw StateError('network'),
        profileFallback: (id) async => {'id': id, 'username': 'fb'},
      );

      final result = await client.getProfile('u1');
      expect(result.data!['username'], 'fb');
    });

    test('failed fallback returns null (never throws)', () async {
      final client = CachedReadsClient(
        invoker: (name, body) async => _fnError('x', 500),
        profileFallback: (id) async => throw StateError('supabase down'),
      );

      final result = await client.getProfile('u1');
      expect(result.data, isNull);
    });
  });

  group('CachedReadsClient.getGroup', () {
    test('returns group from edge function', () async {
      final client = CachedReadsClient(
        invoker: (name, body) async => {'id': 'g1', 'name': 'Fight Club'},
      );
      final result = await client.getGroup('g1');
      expect(result.data!['name'], 'Fight Club');
    });

    test('returns null on error (never throws)', () async {
      final client = CachedReadsClient(
        invoker: (name, body) async => _fnError('x', 500),
      );
      expect((await client.getGroup('g1')).data, isNull);
    });

    test('returns null on 404', () async {
      final client = CachedReadsClient(
        invoker: (name, body) async => _fnError('nf', 404),
      );
      expect((await client.getGroup('g1')).data, isNull);
    });
  });

  group('CachedReadsClient.getFeed', () {
    test('parses posts and next_cursor', () async {
      final client = CachedReadsClient(
        invoker: (name, body) async => {
          'posts': [
            {'id': 'p1', 'author_id': 'u1', 'content': 'hello'},
          ],
          'next_cursor': '2026-01-01T00:00:00Z',
        },
      );
      final result = await client.getFeed(cursor: '0', limit: 20);
      expect(result.data!.posts.length, 1);
      expect(result.nextCursor, '2026-01-01T00:00:00Z');
      expect(result.data!.hasMore, isTrue);
    });

    test('returns empty page on error (never throws)', () async {
      final client = CachedReadsClient(
        invoker: (name, body) async => _fnError('x', 500),
      );
      final result = await client.getFeed();
      expect(result.data, isNotNull);
      expect(result.data!.posts, isEmpty);
      expect(result.nextCursor, isNull);
      expect(result.data!.hasMore, isFalse);
    });
  });

  group('CachedReadsClient.invalidate', () {
    test('invalidations swallow edge failures (fire-and-forget)', () async {
      final client = CachedReadsClient(
        invoker: (name, body) async => _fnError('x', 500),
      );
      // Must complete without throwing.
      await client.invalidateProfile('u1');
      await client.invalidateGroup('g1');
      await client.invalidateFeed('0');
    });

    test('invalidations send action/namespace/token', () async {
      final seen = <Map<String, dynamic>>[];
      final completer = Completer<void>();
      final client = CachedReadsClient(
        invoker: (name, body) async {
          seen.add(body);
          if (seen.length >= 3) completer.complete();
          return {'ok': true};
        },
      );
      unawaited(client.invalidateProfile('u9'));
      unawaited(client.invalidateGroup('g9'));
      unawaited(client.invalidateFeed('abc'));

      // Wait until all three invalidation calls have been issued.
      await completer.future;

      final invalidates = seen.where((b) => b['action'] == 'invalidate').toList();
      expect(invalidates, hasLength(3));

      final tokens = invalidates.map((b) => b['token'] as String).toSet();
      expect(tokens, contains('u:u9'));
      expect(tokens, contains('g:g9'));
      expect(tokens, contains('feed:abc:20'));
      final namespaces =
          invalidates.map((b) => b['namespace'] as String).toSet();
      expect(namespaces, containsAll(<String>['profiles', 'groups', 'feed']));
    });
  });

  group('CachedReadsClient.health', () {
    test('returns health payload', () async {
      final client = CachedReadsClient(
        invoker: (name, body) async => {'status': 'ok', 'cache_enabled': true},
      );
      final h = await client.health();
      expect(h['status'], 'ok');
    });

    test('returns empty map on error (never throws)', () async {
      final client = CachedReadsClient(
        invoker: (name, body) async => _fnError('x', 500),
      );
      expect(await client.health(), isEmpty);
    });
  });

  group('FeedPage', () {
    test('hasMore reflects a non-null next cursor', () {
      expect(const FeedPage(posts: []).hasMore, isFalse);
      expect(const FeedPage(posts: [], nextCursor: 'x').hasMore, isTrue);
    });
  });
}
