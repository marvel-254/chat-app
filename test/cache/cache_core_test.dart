import 'dart:convert';
import 'dart:math';

import 'package:bro_chat/services/cache/cache_core.dart';
import 'package:bro_chat/services/cache/upstash_transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'fake_upstash.dart';

void main() {
  // Deterministic PRNG for jitter assertions.
  final seededRandom = Random(42);
  group('CachePolicy', () {
    test('key is namespaced and versioned', () {
      final p = CachePolicy(
        namespace: 'profiles',
        defaultTtl: const Duration(minutes: 10),
        version: 3,
      );
      expect(p.key('abc123'), 'bro:v3:profiles:abc123');
    });

    test('rejects empty key fragments', () {
      expect(
        () => CachePolicy(namespace: 'x', defaultTtl: const Duration(minutes: 1))
            .key(''),
        throwsA(isA<CacheException>()),
      );
    });

    test('rejects unsafe characters in key fragments', () {
      expect(
        () => CachePolicy(namespace: 'x', defaultTtl: const Duration(minutes: 1))
            .key('a b;drop'),
        throwsA(isA<CacheException>()),
      );
    });

    test('clamps TTL to max and rejects non-positive as no-cache', () {
      final p = CachePolicy(
        namespace: 'x',
        defaultTtl: const Duration(minutes: 1),
        maxTtl: const Duration(seconds: 30),
      );
      expect(p.clampTtl(const Duration(hours: 1)), const Duration(seconds: 30));
      expect(p.clampTtl(const Duration(seconds: 5)), const Duration(seconds: 5));
      expect(p.clampTtl(Duration.zero), Duration.zero);
      expect(p.clampTtl(const Duration(seconds: -1)), Duration.zero);
    });

    test('encode stores strings verbatim and JSON-encodes others', () {
      expect(CachePolicy.encode('hello'), 'hello');
      expect(CachePolicy.encode({'a': 1}), '{"a":1}');
    });
  });

  group('RetryPolicy', () {
    test('delays grow exponentially up to max', () {
      final r = RetryPolicy(
        initialDelay: const Duration(milliseconds: 100),
        maxDelay: const Duration(milliseconds: 800),
        jitterFactor: 0,
      );
      expect(r.delayFor(1), const Duration(milliseconds: 100));
      expect(r.delayFor(2), const Duration(milliseconds: 200));
      expect(r.delayFor(3), const Duration(milliseconds: 400));
      expect(r.delayFor(10), const Duration(milliseconds: 800)); // capped
    });

    test('jitter stays within [0, maxDelay]', () {
      final r = RetryPolicy(
        initialDelay: const Duration(milliseconds: 100),
        maxDelay: const Duration(milliseconds: 400),
        jitterFactor: 0.5,
        random: () => seededRandom, // deterministic low jitter
      );
      final d = r.delayFor(1);
      expect(d.inMilliseconds, greaterThanOrEqualTo(50));
      expect(d.inMilliseconds, lessThanOrEqualTo(150));
    });
  });

  group('CacheOperationRunner', () {
    test('single-flights concurrent identical keys', () async {
      final transport = FakeUpstashTransport();
      final runner = CacheOperationRunner(
        transport: transport,
        timeout: const Duration(seconds: 2),
        retry: const RetryPolicy(maxAttempts: 1),
      );
      var upstreamCalls = 0;
      Future<Object?> action() async {
        upstreamCalls++;
        await Future<void>.delayed(const Duration(milliseconds: 50));
        return 'value';
      }

      final results = await Future.wait([
        runner.run('k1', action),
        runner.run('k1', action),
        runner.run('k1', action),
      ]);
      expect(upstreamCalls, 1);
      expect(results, everyElement('value'));
    });

    test('does not coalesce different keys', () async {
      final transport = FakeUpstashTransport();
      final runner = CacheOperationRunner(
        transport: transport,
        retry: const RetryPolicy(maxAttempts: 1),
      );
      var calls = 0;
      Future<Object?> action() async {
        calls++;
        return calls;
      }

      await Future.wait([runner.run('k1', action), runner.run('k2', action)]);
      expect(calls, 2);
    });

    test('retries transient failures then succeeds', () async {
      final transport = FakeUpstashTransport();
      final runner = CacheOperationRunner(
        transport: transport,
        timeout: const Duration(seconds: 2),
        retry: const RetryPolicy(
          maxAttempts: 3,
          initialDelay: Duration.zero,
          jitterFactor: 0,
        ),
      );
      var attempts = 0;
      Future<Object?> action() async {
        attempts++;
        if (attempts < 3) throw const CacheException('blip');
        return 'ok';
      }

      expect(await runner.run('k', action), 'ok');
      expect(attempts, 3);
    });

    test('gives up after maxAttempts and throws CacheException', () async {
      final transport = FakeUpstashTransport();
      final runner = CacheOperationRunner(
        transport: transport,
        retry: const RetryPolicy(
          maxAttempts: 2,
          initialDelay: Duration.zero,
          jitterFactor: 0,
        ),
      );
      var attempts = 0;
      Future<Object?> action() async {
        attempts++;
        throw const CacheException('down');
      }

      await expectLater(runner.run('k', action), throwsA(isA<CacheException>()));
      expect(attempts, 2);
    });

    test('applies the operation timeout', () async {
      final transport = FakeUpstashTransport();
      final runner = CacheOperationRunner(
        transport: transport,
        timeout: const Duration(milliseconds: 20),
        retry: const RetryPolicy(
          maxAttempts: 1,
          initialDelay: Duration.zero,
          jitterFactor: 0,
        ),
      );
      Future<Object?> slow() =>
          Future<Object?>.delayed(const Duration(seconds: 1), () => 'late');

      await expectLater(runner.run('k', slow), throwsA(isA<CacheException>()));
    });
  });

  group('UpstashRedisTransport envelope', () {
    test('parses {result: ...} envelope', () async {
      // Build a transport with a fake client that returns an Upstash envelope.
      final client = _FakeClient(upstashEnvelope('cached-value'));
      final transport = UpstashRedisTransport(
        url: 'https://example.upstash.io',
        token: 't',
        client: client,
      );
      final result = await transport.send(<Object?>['GET', 'k']);
      expect(result, 'cached-value');
      client.close();
    });

    test('throws CacheException on HTTP error', () async {
      final client = _FakeClient('nope', statusCode: 500);
      final transport = UpstashRedisTransport(
        url: 'https://example.upstash.io',
        token: 't',
        client: client,
      );
      await expectLater(
        transport.send(<Object?>['GET', 'k']),
        throwsA(isA<CacheException>()),
      );
      client.close();
    });
  });
}

class _FakeClient extends http.BaseClient {
  _FakeClient(this.body, {this.statusCode = 200});
  final String body;
  final int statusCode;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(body)),
      statusCode,
      request: request,
    );
  }
}