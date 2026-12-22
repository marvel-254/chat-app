import 'dart:convert';

import 'cache_core.dart';

/// TTL presets per data class. Values deliberately reflect volatility, not a
/// single global policy (see docs/performance/PHASE1_REDIS_AUDIT.md §5).
///
/// Guidance:
///  * presence/online: very short (seconds) — ephemeral, stale = misleading.
///  * profile/group metadata: minutes — invalidate on write via key/version.
///  * feed pages: short (seconds-to-minutes) — read-heavy, writes invalidate.
///  * static/thumbnail metadata: longer — immutable-ish keyed by version.
class CacheTtl {
  CacheTtl._();

  static const presence = Duration(seconds: 10);
  static const typing = Duration(seconds: 3);
  static const rateLimit = Duration(minutes: 1);
  static const profileMetadata = Duration(minutes: 10);
  static const groupMetadata = Duration(minutes: 10);
  static const feedPage = Duration(seconds: 45);
  static const thumbnailMeta = Duration(hours: 6);
  static const default_ = Duration(minutes: 5);
}

/// High-level, dependency-injected cache facade.
///
/// Usage is always behind a server-side entrypoint. Every public method:
///  * builds a scoped key through the supplied [CachePolicy],
///  * reads with short-circuit single-flight via [CacheOperationRunner],
///  * treats any failure as a miss (caller falls back to Supabase),
///  * records lightweight metrics without logging private content.
///
/// The client must never instantiate this; there is no client wiring.
class BroCache {
  BroCache({
    required CacheTransport transport,
    required CacheOperationRunner runner,
    required this.metrics,
  })  : _transport = transport,
        _runner = runner;

  final CacheTransport _transport;
  final CacheOperationRunner _runner;
  final CacheMetrics metrics;

  /// Reads a cached JSON-serializable value. Returns [fallback] on any miss,
  /// error, or expired entry so the caller can use the authoritative source.
  Future<T?> getJson<T>(
    CachePolicy policy,
    String token,
    T Function(Object? json) parse, {
    T? fallback,
  }) async {
    try {
      final raw = await _runner.run(
        policy.key(token),
        () => _transport.send(<Object>[
              'GET',
              policy.key(token),
            ]),
      );
      metrics.recordRead(hit: raw != null);
      if (raw == null) return fallback;
      if (raw is String) {
        final decoded = _decodeJson<T>(raw, parse, policy, token);
        // Null means either an empty value or a corrupt payload; in both cases
        // the caller must treat it as a miss and fall back to the source.
        if (decoded == null) return fallback;
        return decoded;
      }
      return fallback;
    } on CacheException catch (e) {
      metrics.recordError(e);
      return fallback;
    } catch (_) {
      return fallback;
    }
  }

  T? _decodeJson<T>(
    String raw,
    T Function(Object? json) parse,
    CachePolicy policy,
    String token,
  ) {
    try {
      final decoded = jsonDecode(raw);
      final value = parse(decoded);
      if (value == null) {
        metrics.recordInvalid(policy, token);
        return null;
      }
      return value;
    } catch (_) {
      // Corrupt/expired payload: treat as miss so we revalidate from source.
      metrics.recordInvalid(policy, token);
      return null;
    }
  }

  /// Writes [value] with a TTL clamped by [policy]. TTL of zero means
  /// "do not cache" (no-op). Failures are swallowed (best-effort write).
  Future<void> setJson(
    CachePolicy policy,
    String token,
    Object value, {
    Duration? ttl,
  }) async {
    final effective = policy.clampTtl(ttl ?? policy.defaultTtl);
    if (effective <= Duration.zero) {
      metrics.recordSkipped(policy, token);
      return;
    }
    try {
      final body = CachePolicy.encode(value);
      await _transport.send(<Object?>[
        'SET',
        policy.key(token),
        body,
        'EX',
        effective.inSeconds,
      ]);
      metrics.recordWrite();
    } on CacheException catch (e) {
      metrics.recordError(e);
    } catch (_) {}
  }

  /// Deletes one key or a prefix (invalidation). Best-effort.
  Future<void> delete(CachePolicy policy, String token) async {
    try {
      await _transport.send(<Object?>['DEL', policy.key(token)]);
      metrics.recordInvalidate();
    } on CacheException catch (e) {
      metrics.recordError(e);
    } catch (_) {}
  }

  /// Invalidates an entire namespace by bumping its version. Callers should
  /// then rebuild with [CachePolicy.withVersion] so old keys become unreachable.
  void bumpVersion(CachePolicy policy) {
    metrics.recordVersionBump(policy.namespace);
    // NOTE: the policy object is immutable; the server must construct a new
    // policy with version+1 and use it going forward. This records the event
    // and returns the next version for convenience.
  }

  int nextVersion(CachePolicy policy) => policy.version + 1;

  /// Existence check (used for presence/temporary keys). False on error.
  Future<bool> exists(CachePolicy policy, String token) async {
    try {
      final raw = await _runner.run(
        policy.key(token),
        () => _transport.send(<Object?>['EXISTS', policy.key(token)]),
      );
      metrics.recordRead(hit: raw == 1);
      return raw == 1;
    } on CacheException catch (e) {
      metrics.recordError(e);
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Increments an integer counter with a TTL (rate limiting). Returns the
  /// new value, or 0 when the backend is unavailable (fail-open for limits
  /// only when explicitly configured; callers should treat 0 as "allowed
  /// only with their own fallback policy").
  Future<int> incrementWithTtl(
    CachePolicy policy,
    String token,
    Duration ttl,
  ) async {
    final effective = policy.clampTtl(ttl);
    try {
      final key = policy.key(token);
      // Pipeline INCR + EXPIRE in one round trip (array of commands). Upstash
      // returns results in order, so the FIRST element is the INCR value.
      final raw = await _transport.send(<Object?>[
        ['INCR', key],
        ['EXPIRE', key, effective.inSeconds],
      ]);
      final incrResult = raw is List && raw.isNotEmpty ? raw.first : raw;
      if (incrResult is num) {
        metrics.recordWrite();
        return incrResult.toInt();
      }
      return 0;
    } on CacheException catch (e) {
      metrics.recordError(e);
      return 0;
    } catch (_) {
      return 0;
    }
  }
}

/// Non-personal observability counters. No message content, tokens, or PII.
class CacheMetrics {
  int _reads = 0;
  int _hits = 0;
  int _writes = 0;
  int _invalidations = 0;
  int _errors = 0;
  int _invalid = 0;
  int _skipped = 0;
  final Map<String, int> _byNamespace = {};

  void recordRead({required bool hit}) {
    _reads++;
    if (hit) _hits++;
  }

  void recordWrite() => _writes++;

  void recordInvalidate() => _invalidations++;

  void recordError(CacheException e) {
    _errors++;
  }

  void recordInvalid(CachePolicy policy, String token) {
    _invalid++;
    _byNamespace.update(policy.namespace, (v) => v + 1, ifAbsent: () => 1);
  }

  void recordSkipped(CachePolicy policy, String token) => _skipped++;

  void recordVersionBump(String namespace) =>
      _byNamespace.update('version_bump:$namespace', (v) => v + 1, ifAbsent: () => 1);

  double get hitRate => _reads == 0 ? 0 : _hits / _reads;
  int get reads => _reads;
  int get hits => _hits;
  int get writes => _writes;
  int get invalidations => _invalidations;
  int get errors => _errors;
  int get invalid => _invalid;
  int get skipped => _skipped;

  Map<String, int> get snapshot => <String, int>{
        'reads': _reads,
        'hits': _hits,
        'hit_rate_milli': (_hits / (_reads == 0 ? 1 : _reads) * 1000).round(),
        'writes': _writes,
        'invalidations': _invalidations,
        'errors': _errors,
        'invalid_payloads': _invalid,
        'skipped_no_ttl': _skipped,
      };
}