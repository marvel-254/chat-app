// Shared, dependency-free building blocks for Bro's server-side cache layer.
//
// Pure Dart (no Flutter, no network) so it is unit-testable and reusable by any
// server-side host. The client never imports it and never holds Redis creds.
//
// Design constraints (docs/performance/PHASE1_REDIS_AUDIT.md §3–§5):
//  * Values are opaque strings/bytes; this layer never interprets them.
//  * Every failure becomes a "miss"/exception; callers MUST fall back to the
//    authoritative source (Supabase). A cache error never makes the app fail.
//  * Keys are namespaced/versioned; authorization stays with Supabase RLS.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

/// Thrown when the cache backend cannot be reached or misbehaves.
///
/// Callers treat any [CacheException] as a miss and fall back to Supabase.
class CacheException implements Exception {
  const CacheException(this.message, {this.cause});
  final String message;
  final Object? cause;

  @override
  String toString() => 'CacheException: $message'
      '${cause == null ? '' : ' (cause: $cause)'}';
}

/// Transport used by [RedisCacheClient] to talk to Upstash REST.
///
/// Injectable so retry/singleflight/TTL logic is testable without network.
abstract class CacheTransport {
  /// Sends a single Redis command array (e.g. `['GET','k']`) to Upstash and
  /// returns the parsed result (or null for an empty/404 response).
  /// Throws [CacheException] on transport/HTTP failure.
  Future<Object?> send(List<Object?> command);
}

/// Per-command timeout applied to every logical operation.
typedef OperationTimeout = Duration;

/// Namespaced key + TTL policy for one cache family.
class CachePolicy {
  const CachePolicy({
    required this.namespace,
    required this.defaultTtl,
    this.maxTtl,
    this.version = 1,
  });

  /// Logical bucket, e.g. `profiles`, `groups`, `feed`, `presence`.
  final String namespace;

  /// Default time-to-live when a caller does not pass one.
  final Duration defaultTtl;

  /// Hard ceiling so a caller cannot pin data forever.
  final Duration? maxTtl;

  /// Bumped to invalidate a whole namespace atomically (keys change prefix).
  final int version;

  /// Normalizes/validates a policy (not const): non-positive default TTL is
  /// treated as "no caching"; max TTL must not be below the default.
  factory CachePolicy.normalized({
    required String namespace,
    required Duration defaultTtl,
    Duration? maxTtl,
    int version = 1,
  }) {
    final effectiveDefault = defaultTtl < Duration.zero ? Duration.zero : defaultTtl;
    final effectiveMax = (maxTtl == null || maxTtl < effectiveDefault)
        ? (effectiveDefault == Duration.zero ? null : effectiveDefault)
        : maxTtl;
    return CachePolicy(
      namespace: namespace,
      defaultTtl: effectiveDefault,
      maxTtl: effectiveMax,
      version: version,
    );
  }

  CachePolicy withVersion(int v) => CachePolicy(
        namespace: namespace,
        defaultTtl: defaultTtl,
        maxTtl: maxTtl,
        version: v,
      );

  /// Sanitizes a caller-provided key fragment into a safe token. Rejects empty,
  /// over-long, whitespace/control/separator-containing fragments. Cross-user
  /// isolation is the caller's responsibility (include scoped ids); this only
  /// enforces transport safety.
  static String sanitizeToken(String input, {int maxLength = 120}) {
    if (input.isEmpty) {
      throw const CacheException('cache key fragment must not be empty');
    }
    if (input.length > maxLength) {
      throw CacheException('cache key fragment too long (${input.length} > $maxLength)');
    }
    if (!RegExp(r'^[A-Za-z0-9._:-]+$').hasMatch(input)) {
      throw CacheException('cache key fragment contains disallowed characters');
    }
    return input;
  }

  /// Full Redis key: `bro:{version}:{namespace}:{token}`.
  String key(String token) =>
      'bro:v$version:${sanitizeToken(namespace)}:${sanitizeToken(token)}';

  /// Clamps a requested TTL to [maxTtl] and rejects non-positive values with a
  /// zero (i.e. caller explicitly wants no caching).
  Duration clampTtl(Duration requested) {
    if (requested <= Duration.zero) return Duration.zero;
    final limit = maxTtl ?? requested;
    return requested < limit ? requested : limit;
  }

  /// Serializes a value for storage. Strings are stored verbatim; everything
  /// else is JSON.
  static String encode(Object value) =>
      value is String ? value : jsonEncode(value);
}

/// Throttled retry with exponential backoff and jitter for transient failures.
class RetryPolicy {
  const RetryPolicy({
    this.maxAttempts = 3,
    this.initialDelay = const Duration(milliseconds: 200),
    this.maxDelay = const Duration(seconds: 4),
    this.jitterFactor = 0.5,
    math.Random Function()? random,
  })  : _random = random ?? math.Random.new;

  final int maxAttempts;
  final Duration initialDelay;
  final Duration maxDelay;
  final double jitterFactor;
  final math.Random Function() _random;

  /// Normalizes/validates a retry policy (not const).
  factory RetryPolicy.normalized({
    int maxAttempts = 3,
    Duration initialDelay = const Duration(milliseconds: 200),
    Duration? maxDelay,
    double jitterFactor = 0.5,
    math.Random Function()? random,
  }) {
    final safeInitial = initialDelay <= Duration.zero ? const Duration(milliseconds: 200) : initialDelay;
    final cap = maxDelay ?? safeInitial * 20;
    final safeCap = cap < safeInitial ? safeInitial : cap;
    return RetryPolicy(
      maxAttempts: maxAttempts < 1 ? 1 : maxAttempts,
      initialDelay: safeInitial,
      maxDelay: safeCap,
      jitterFactor: jitterFactor.clamp(0.0, 1.0),
      random: random,
    );
  }

  /// Delay before retry number [failedAttempt] (1-based).
  Duration delayFor(int failedAttempt) {
    final shift = (failedAttempt - 1).clamp(0, 20);
    final base = initialDelay * (1 << shift);
    final capped = base > maxDelay ? maxDelay : base;
    if (jitterFactor == 0) return capped;
    final jitter = capped.inMicroseconds *
        jitterFactor *
        (_random().nextDouble() * 2 - 1);
    final jittered = capped.inMicroseconds + jitter.round();
    return Duration(microseconds: jittered.clamp(0, maxDelay.inMicroseconds));
  }
}

/// Executes an upstream action with timeout + retry/backoff/jitter and
/// single-flight coalescing per key (cache-stampede guard).
///
/// The in-flight map is process-global but keyed by a caller-supplied string
/// that must include the user/conversation scope, so concurrent callers for the
/// same logical read share one upstream request while different scopes do not.
class CacheOperationRunner {
  CacheOperationRunner({
    required this.transport,
    this.timeout = const Duration(seconds: 2),
    this.retry = const RetryPolicy(),
  });

  final CacheTransport transport;
  final OperationTimeout timeout;
  final RetryPolicy retry;

  static final Map<String, Future<Object?>> _inFlight = <String, Future<Object?>>{};

  /// Runs [action] for [key], sharing an in-flight promise among callers with
  /// the same [key]. Throws [CacheException] after retries are exhausted; the
  /// caller catches it and falls back to the authoritative source.
  Future<Object?> run(
    String key,
    Future<Object?> Function() action,
  ) {
    final existing = _inFlight[key];
    if (existing != null) return existing;

    final completer = Completer<Object?>();
    _inFlight[key] = completer.future;
    unawaited(
      _execute(action).then(
        (value) {
          if (!completer.isCompleted) completer.complete(value);
        },
        onError: (Object error, StackTrace stack) {
          if (!completer.isCompleted) completer.completeError(error, stack);
        },
      ).whenComplete(() {
        _inFlight.remove(key);
      }),
    );
    return completer.future;
  }

  Future<Object?> _execute(Future<Object?> Function() action) async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await action().timeout(timeout);
      } on TimeoutException {
        if (attempt >= retry.maxAttempts) {
          throw const CacheException('cache operation timed out');
        }
        await Future<void>.delayed(retry.delayFor(attempt));
      } on CacheException {
        if (attempt >= retry.maxAttempts) rethrow;
        await Future<void>.delayed(retry.delayFor(attempt));
      } catch (e) {
        if (attempt >= retry.maxAttempts) {
          throw CacheException('cache operation failed', cause: e);
        }
        await Future<void>.delayed(retry.delayFor(attempt));
      }
    }
  }

  /// Clears in-flight entries (tests/shutdown). Not normally needed.
  static void reset() => _inFlight.clear();
}