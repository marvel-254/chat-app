import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_release.dart';
import 'apk_selection.dart';
import 'update_check_client.dart';

/// A coordinated check that also carries the release APK assets so the caller
/// can select an architecture-specific build without a second request.
sealed class CoordinatedCheck {
  const CoordinatedCheck();
}

/// A newer stable release is available, with its assets selected for [deviceAbi]
/// when possible. [selection] is null when no compatible APK could be chosen.
class CoordinatedAvailable extends CoordinatedCheck {
  const CoordinatedAvailable({
    required this.release,
    required this.selection,
  });
  final AppRelease release;
  final ApkSelection? selection;
}

/// The check succeeded and the installed version is current.
class CoordinatedUpToDate extends CoordinatedCheck {
  const CoordinatedUpToDate();
}

/// The check could not run (offline / rate-limited / error) or was throttled.
sealed class CoordinatedNotAvailable extends CoordinatedCheck {
  const CoordinatedNotAvailable();
}

class CoordinatedOffline extends CoordinatedNotAvailable {
  const CoordinatedOffline();
}

class CoordinatedRateLimited extends CoordinatedNotAvailable {
  const CoordinatedRateLimited(this.retryAfter);
  final Duration? retryAfter;
}

class CoordinatedError extends CoordinatedNotAvailable {
  const CoordinatedError(this.message);
  final String message;
}

class CoordinatedThrottled extends CoordinatedNotAvailable {
  const CoordinatedThrottled();
}

/// Coordinates update checks: throttling, ETag caching, in-flight
/// deduplication, rate-limit backoff, and explicit result states.
///
/// The coordinator owns *when* and *how often* to check; the injected
/// [GitHubReleaseClient] owns the HTTP. It does not decide APK selection —
/// callers use [UpdateCheckResult] to present/update.
class UpdateCheckCoordinator {
  UpdateCheckCoordinator({
    required GitHubReleaseClient client,
    required SharedPreferences prefs,
    this.checkInterval = const Duration(hours: 6),
    this.now = _wallNow,
  }) : _client = client, _prefs = prefs;

  final GitHubReleaseClient _client;
  final SharedPreferences _prefs;

  /// Default automatic check interval. Preserved from `AppUpdate.checkInterval`.
  final Duration checkInterval;

  /// Injected clock for deterministic tests.
  final DateTime Function() now;

  static DateTime _wallNow() => DateTime.now();

  static const _lastCheckKey = 'app_update_last_check_ts';
  static const _etagKey = 'app_update_etag';
  static const _cachedReleaseKey = 'app_update_cached_release';
  static const _rateLimitedUntilKey = 'app_update_rate_limited_until';
  static const _cachedAssetsKey = 'app_update_cached_assets';

  /// In-flight guard so simultaneous checks share a single request.
  Future<UpdateCheckResult>? _inFlight;

  /// True when a check is currently running (exposed for tests/diagnostics).
  bool get isChecking => _inFlight != null;

  /// The ETag of the last successfully fetched release, if any.
  String? get lastEtag => _prefs.getString(_etagKey);

  /// Last successful check timestamp (UTC ms since epoch), or null.
  int? get lastCheckMs {
    final value = _prefs.getInt(_lastCheckKey);
    return value;
  }

  /// Whether an automatic check is allowed right now (throttle not elapsed and
  /// not in a rate-limit backoff).
  bool get isAutomaticCheckAllowed {
    final nowMs = now().millisecondsSinceEpoch;
    final until = _prefs.getInt(_rateLimitedUntilKey) ?? 0;
    if (nowMs < until) return false;
    final last = lastCheckMs ?? 0;
    return nowMs - last >= checkInterval.inMilliseconds;
  }

  /// Run an update check.
  ///
  /// [force] bypasses the automatic throttle (e.g. an explicit user request).
  /// Simultaneous calls share one in-flight request. Network failures are
  /// reported as [UpdateOffline]/[UpdateRateLimited]/[UpdateError] — never as
  /// [UpToDate].
  Future<UpdateCheckResult> check({
    required String currentVersion,
    bool force = false,
  }) {
    // Deduplicate concurrent calls into a single in-flight request.
    final existing = _inFlight;
    if (existing != null) return existing;

    final future = _performCheck(currentVersion: currentVersion, force: force)
        .whenComplete(() => _inFlight = null);
    _inFlight = future;
    return future;
  }

  Future<UpdateCheckResult> _performCheck({
    required String currentVersion,
    required bool force,
  }) async {
    if (!force && !isAutomaticCheckAllowed) {
      // Still refresh the cached metadata if we hold a valid ETag without
      // hitting the network is not possible; simply report up-to-date-only if
      // a cached release is newer. But per spec we must not treat throttle as
      // "up to date" when a check hasn't happened. Return a dedicated result.
      return _throttledResult(currentVersion);
    }

    // A forced check bypasses the throttle but still revalidates
    // conditionally when we hold an ETag, so a 304 reuses the cache.
    final etag = lastEtag;

    try {
      final response = await _client.fetchLatest(
        ifNoneMatch: etag,
        // Network timeouts: bounded, no retry storms.
        timeout: const Duration(seconds: 15),
      );

      if (response == null) {
        // 304 Not Modified: reuse cached release metadata.
        final cached = _readCachedRelease();
        if (cached == null) {
          // No cache to reuse but got 304 — treat as an error rather than
          // claiming up-to-date without metadata.
          return const UpdateError('Received 304 without cached metadata.');
        }
        return _classify(cached, currentVersion);
      }

      // Persist ETag + release metadata + raw assets for the next conditional
      // request and for asset selection without a second call.
      await _prefs.setString(_etagKey, response.etag ?? '');
      await _prefs.setString(_cachedReleaseKey, _encodeRelease(response.release));
      await _prefs.setString(
        _cachedAssetsKey,
        jsonEncode(response.assets),
      );
      await _prefs.setInt(
        _lastCheckKey,
        now().millisecondsSinceEpoch,
      );
      // Clear any rate-limit backoff on success.
      await _prefs.remove(_rateLimitedUntilKey);

      return _classify(response.release, currentVersion);
    } on UpdateRateLimited catch (e) {
      // Back off according to Retry-After, or a sane default.
      final delay = e.retryAfter ?? const Duration(minutes: 5);
      await _prefs.setInt(
        _rateLimitedUntilKey,
        now().add(delay).millisecondsSinceEpoch,
      );
      return UpdateRateLimited(retryAfter: delay);
    } on UpdateOffline {
      // Do not update lastCheck: a failure is not a successful check, and we
      // should avoid hammering a dead network. The next allowed attempt will
      // retry after the normal interval.
      return const UpdateOffline();
    } on GitHubReleaseException catch (e) {
      return UpdateError(e.message);
    } catch (e) {
      return UpdateError('Update check failed: $e');
    }
  }

  /// Like [check], but also resolves the APK asset for [deviceAbi] and reports a
/// clear reason when no compatible artifact exists (ambiguous split, missing
/// ABI, or a release that cannot be verified). Assets are cached by [check] so
/// this needs no extra network call.
Future<CoordinatedCheck> checkWithAssets({
  required String currentVersion,
  String? deviceAbi,
  bool force = false,
}) async {
  final result = await check(currentVersion: currentVersion, force: force);
  if (result is! UpdateAvailable) return _augment(result);
  final assets = _readCachedAssets();
  if (assets == null) {
    return const CoordinatedError(
      'Release metadata is cached without APK assets.',
    );
  }
  final selection = selectApk(assets, deviceAbi);
    return switch (selection) {
      final ApkChosen chosen => CoordinatedAvailable(
          release: result.release,
          selection: chosen,
        ),
      ApkAmbiguous(:final count) => CoordinatedError(
          'Multiple APK builds match this device ABI ($count matches); '
              'the release is ambiguous and cannot be installed safely.',
        ),
      ApkIncompatible() => const CoordinatedError(
          'No APK build matches this device ABI. '
              'The latest release has no compatible build for this device.',
        ),
    };
}

CoordinatedCheck _augment(UpdateCheckResult result) {
  switch (result) {
    case UpdateAvailable():
      return const CoordinatedError(
        'Release metadata is cached without APK assets.',
      );
    case UpToDate():
      return const CoordinatedUpToDate();
    case UpToDateThrottled():
      return const CoordinatedThrottled();
    case UpdateOffline():
      return const CoordinatedOffline();
    case UpdateRateLimited(:final retryAfter):
      return CoordinatedRateLimited(retryAfter);
    case UpdateError(:final message):
      return CoordinatedError(message);
  }
}
    UpdateCheckResult _throttledResult(String currentVersion) {
    // If we already hold cached metadata that is newer, still offer it (the
    // UI may show an existing prompt) but the check itself was skipped.
    final cached = _readCachedRelease();
    if (cached != null) {
      final classified = _classify(cached, currentVersion);
      if (classified is UpdateAvailable) return classified;
    }
    // We cannot assert "up to date" without a successful check; use a distinct
    // result so callers don't lie to the user.
    return const UpToDateThrottled();
  }

  UpdateCheckResult _classify(AppRelease release, String currentVersion) {
    if (_isNewer(release.tag, currentVersion)) {
      return UpdateAvailable(release);
    }
    return const UpToDate();
  }

  AppRelease? _readCachedRelease() {
    final raw = _prefs.getString(_cachedReleaseKey);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return GitHubReleaseClient.parseRelease(decoded);
    } catch (_) {
      return null;
    }
  }

  List<Map<String, dynamic>>? _readCachedAssets() {
    final raw = _prefs.getString(_cachedAssetsKey);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      return [
        for (final asset in decoded)
          if (asset is Map) Map<String, dynamic>.from(asset),
      ];
    } catch (_) {
      return null;
    }
  }

  String _encodeRelease(AppRelease release) => jsonEncode({
        'tag_name': release.tag,
        'name': release.name,
        'body': release.notes,
        'published_at': release.publishedAt?.toIso8601String(),
        'html_url': release.htmlUrl,
      });

  /// Semantic-version aware "is newer", ignoring prerelease ordering for the
  /// stable-vs-stable comparison. Returns false when either version is invalid.
  static bool _isNewer(String candidate, String current) {
    final c = _parseCore(candidate);
    final u = _parseCore(current);
    if (c == null || u == null) return false;
    for (var i = 0; i < 3; i++) {
      if (c[i] > u[i]) return true;
      if (c[i] < u[i]) return false;
    }
    return false;
  }

  static List<int>? _parseCore(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final core = cleaned.split('+').first;
    final dash = core.indexOf('-');
    final numeric = dash >= 0 ? core.substring(0, dash) : core;
    final parts = numeric.split('.');
    if (parts.length != 3) return null;
    final nums = <int>[];
    for (final part in parts) {
      if (!RegExp(r'^\d+$').hasMatch(part)) return null;
      nums.add(int.parse(part));
    }
    return nums;
  }
}