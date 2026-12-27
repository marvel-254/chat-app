import 'package:flutter_test/flutter_test.dart';

import 'package:bro_chat/services/cached_read_fallback.dart';

void main() {
  test('cached reads are emitted when the cloud value is unavailable', () async {
    List<String>? emitted;

    final didEmit = await CachedReadFallback.emit<String>(
      load: () async => <String>['cached conversation'],
      onCached: (cached) => emitted = cached,
      isActive: () => true,
    );

    expect(didEmit, isTrue);
    expect(emitted, <String>['cached conversation']);
  });

  test('an empty cached list is a valid fallback', () async {
    var emitted = false;

    final didEmit = await CachedReadFallback.emit<String>(
      load: () async => <String>[],
      onCached: (_) => emitted = true,
      isActive: () => true,
    );

    expect(didEmit, isTrue);
    expect(emitted, isTrue);
  });

  test('a cache load cannot publish after the account changes', () async {
    var active = true;
    List<String>? emitted;

    final didEmit = await CachedReadFallback.emit<String>(
      load: () async {
        active = false;
        return <String>['previous account'];
      },
      onCached: (cached) => emitted = cached,
      isActive: () => active,
    );

    expect(didEmit, isFalse);
    expect(emitted, isNull);
  });

  test('a missing cache does not fabricate an empty success', () async {
    var emitted = false;

    final didEmit = await CachedReadFallback.emit<String>(
      load: () async => null,
      onCached: (_) => emitted = true,
      isActive: () => true,
    );

    expect(didEmit, isFalse);
    expect(emitted, isFalse);
  });
}
