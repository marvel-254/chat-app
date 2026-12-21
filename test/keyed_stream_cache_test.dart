import 'dart:async';
import 'package:bro_chat/services/keyed_stream_cache.dart';
import 'package:flutter_test/flutter_test.dart';

/// Regression guard for the shared conversation-stream cache.
///
/// The whole point of Stage 4 is that all listeners for one user share a single
/// upstream controller instead of each opening a duplicate Realtime channel.
/// This test locks in the dedupe that `Supa.watchConversations` delegates to,
/// without needing a live Supabase client.
void main() {
  test('getOrCreate returns the same controller for repeated keys', () {
    final cache = KeyedStreamCache<String, StreamController<int>>(
      build: (key) => StreamController<int>.broadcast(),
    );

    final first = cache.getOrCreate('u1');
    final second = cache.getOrCreate('u2');

    // Same key -> same instance; different key -> distinct instance.
    expect(first, same(cache.getOrCreate('u1')));
    expect(first, isNot(second));
    expect(cache.length, 2);
  });

  test('remove drops an entry so a later getOrCreate rebuilds it', () {
    var builds = 0;
    final cache = KeyedStreamCache<String, StreamController<int>>(
      build: (key) {
        builds++;
        return StreamController<int>.broadcast();
      },
    );

    final a = cache.getOrCreate('u1');
    expect(builds, 1);
    expect(cache.containsKey('u1'), isTrue);

    expect(cache.remove('u1'), isTrue);
    expect(cache.containsKey('u1'), isFalse);
    expect(cache.remove('u1'), isFalse); // idempotent

    final b = cache.getOrCreate('u1');
    expect(a, isNot(b));
    expect(builds, 2);
  });

  test('clear drops every entry', () {
    final cache = KeyedStreamCache<String, StreamController<int>>(
      build: (key) => StreamController<int>.broadcast(),
    );
    cache.getOrCreate('u1');
    cache.getOrCreate('u2');
    expect(cache.length, 2);

    cache.clear();
    expect(cache.length, 0);
    expect(cache.containsKey('u1'), isFalse);
  });

  test('build is called at most once per key despite many getOrCreate calls',
      () {
    var builds = 0;
    final cache = KeyedStreamCache<String, StreamController<int>>(
      build: (key) {
        builds++;
        return StreamController<int>.broadcast();
      },
    );
    // Simulate N subscribers arriving before any cancels (the dedupe window).
    for (var i = 0; i < 50; i++) {
      cache.getOrCreate('user-42');
    }
    expect(builds, 1);
    expect(cache.length, 1);
  });
}
