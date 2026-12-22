import 'package:bro_chat/services/cache/bro_cache.dart';
import 'package:bro_chat/services/cache/cache_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_upstash.dart';

void main() {
  late FakeUpstashTransport transport;
  late BroCache cache;
  late CacheOperationRunner runner;

  setUp(() {
    transport = FakeUpstashTransport();
    runner = CacheOperationRunner(
      transport: transport,
      retry: const RetryPolicy(maxAttempts: 1, initialDelay: Duration.zero),
    );
    cache = BroCache(
      transport: transport,
      runner: runner,
      metrics: CacheMetrics(),
    );
  });

  const policy = CachePolicy(
    namespace: 'profiles',
    defaultTtl: Duration(minutes: 10),
  );

  test('set then get round-trips JSON', () async {
    await cache.setJson(policy, 'u1', {'name': 'Alice', 'id': 'u1'},
        ttl: const Duration(minutes: 5));
    expect(transport.raw(policy.key('u1')), contains('Alice'));

    final value = await cache.getJson<Map<String, dynamic>>(
      policy,
      'u1',
      (json) => Map<String, dynamic>.from(json as Map),
    );
    expect(value, {'name': 'Alice', 'id': 'u1'});
    expect(cache.metrics.hits, 1);
  });

  test('miss returns fallback and records a miss', () async {
    final value = await cache.getJson<Map<String, dynamic>>(
      policy,
      'missing',
      (json) => Map<String, dynamic>.from(json as Map),
      fallback: const {'name': 'fallback'},
    );
    expect(value, {'name': 'fallback'});
    expect(cache.metrics.reads, 1);
    expect(cache.metrics.hits, 0);
  });

  test('Redis failure returns fallback (graceful degradation)', () async {
    transport.fail = true;
    final value = await cache.getJson<Map<String, dynamic>>(
      policy,
      'u1',
      (json) => Map<String, dynamic>.from(json as Map),
      fallback: const {'name': 'fb'},
    );
    expect(value, {'name': 'fb'});
    expect(cache.metrics.errors, 1);
  });

  test('zero TTL means do not cache (no-op)', () async {
    await cache.setJson(policy, 'u1', {'a': 1}, ttl: Duration.zero);
    expect(transport.size, 0);
    expect(cache.metrics.skipped, 1);
  });

  test('TTL is clamped by policy maxTtl', () async {
    final capped = CachePolicy(
      namespace: 'profiles',
      defaultTtl: Duration(minutes: 1),
      maxTtl: const Duration(seconds: 30),
    );
    await cache.setJson(capped, 'u1', {'a': 1}, ttl: const Duration(hours: 1));
    expect(transport.raw(capped.key('u1')), isNotNull);
    // EX should be 30, not 3600. Command is ['SET', key, value, 'EX', 30].
    final cmd = transport.lastCommand;
    expect(cmd[0], 'SET');
    expect(cmd[3], 'EX');
    expect(cmd[4], 30);
  });

  test('delete removes the key', () async {
    await cache.setJson(policy, 'u1', {'a': 1}, ttl: const Duration(minutes: 1));
    await cache.delete(policy, 'u1');
    expect(transport.raw(policy.key('u1')), isNull);
    expect(cache.metrics.invalidations, 1);
  });

  test('exists reflects presence', () async {
    expect(await cache.exists(policy, 'u1'), isFalse);
    await cache.setJson(policy, 'u1', {'a': 1}, ttl: const Duration(minutes: 1));
    expect(await cache.exists(policy, 'u1'), isTrue);
  });

  test('incrementWithTtl increments and records write', () async {
    final v1 = await cache.incrementWithTtl(
      const CachePolicy(
        namespace: 'rate',
        defaultTtl: Duration(minutes: 1),
      ),
      'login:u1',
      const Duration(minutes: 1),
    );
    final v2 = await cache.incrementWithTtl(
      const CachePolicy(namespace: 'rate', defaultTtl: Duration(minutes: 1)),
      'login:u1',
      const Duration(minutes: 1),
    );
    expect(v1, 1);
    expect(v2, 2);
    expect(cache.metrics.writes, 2);
  });

  test('corrupt payload is treated as miss and revalidated', () async {
    await cache.setJson(policy, 'u1', {'ok': true}, ttl: const Duration(minutes: 1));
    // Overwrite with a non-JSON value through the public transport path.
    await transport.send(<Object?>['SET', policy.key('u1'), 'not json{', 'EX', 60]);

    final value = await cache.getJson<Map<String, dynamic>>(
      policy,
      'u1',
      (json) => Map<String, dynamic>.from(json as Map),
      fallback: const {'ok': false},
    );
    expect(value, {'ok': false});
    expect(cache.metrics.invalid, 1);
  });

  test('metrics snapshot is stable and hit-rate is 0 with no reads', () {
    expect(cache.metrics.hitRate, 0);
    final snap = cache.metrics.snapshot;
    expect(snap['reads'], 0);
    expect(snap['hit_rate_milli'], 0);
  });

  test('namespaces do not collide', () async {
    await cache.setJson(policy, 'same', {'ns': 'profiles'}, ttl: const Duration(minutes: 1));
    await cache.setJson(
      const CachePolicy(namespace: 'groups', defaultTtl: Duration(minutes: 1)),
      'same',
      {'ns': 'groups'},
      ttl: const Duration(minutes: 1),
    );
    expect(transport.raw(policy.key('same')), contains('profiles'));
    final groups = const CachePolicy(namespace: 'groups', defaultTtl: Duration(minutes: 1));
    final v = await cache.getJson<Map<String, dynamic>>(
      groups,
      'same',
      (json) => Map<String, dynamic>.from(json as Map),
    );
    expect(v, {'ns': 'groups'});
  });
}