import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/app_release.dart';

/// Explicit outcome of a single update check.
///
/// Distinguishes "nothing new" from "we could not check", so callers can show
/// accurate messaging ("BRO is up to date" vs "Unable to check for updates").
sealed class UpdateCheckResult {
  const UpdateCheckResult();
}

/// A newer stable release is available.
class UpdateAvailable extends UpdateCheckResult {
  const UpdateAvailable(this.release);
  final AppRelease release;
}

/// The check succeeded and the installed version is current.
class UpToDate extends UpdateCheckResult {
  const UpToDate();
}

/// The check could not run because the device/network is unavailable.
class UpdateOffline extends UpdateCheckResult {
  const UpdateOffline([this.message]);
  final String? message;
}

/// GitHub rate-limited the request (HTTP 403/429 with rate-limit headers).
class UpdateRateLimited extends UpdateCheckResult {
  const UpdateRateLimited({this.retryAfter});
  final Duration? retryAfter;
}

/// Any other failure (malformed payload, server error, timeout, TLS, ...).
class UpdateError extends UpdateCheckResult {
  const UpdateError(this.message);
  final String message;
}

/// A stable release plus its APK assets, as returned by the GitHub API.
class ReleaseWithAssets {
  const ReleaseWithAssets({
    required this.release,
    required this.assets,
    this.etag,
  });

  final AppRelease release;
  final List<Map<String, dynamic>> assets;
  final String? etag;
}

/// Errors thrown by [GitHubReleaseClient] that carry a stable classification.
class GitHubReleaseException implements Exception {
  const GitHubReleaseException(this.message);
  final String message;

  @override
  String toString() => 'GitHubReleaseException: $message';
}

/// HTTP-layer client for GitHub release metadata with conditional requests.
///
/// Stateless apart from the injected [http.Client]; throttling, caching and
/// in-flight request deduplication live in [UpdateCheckCoordinator].
class GitHubReleaseClient {
  GitHubReleaseClient({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;

  static const _repo = 'marvel-254/chat-app';
  static const _latestUrl =
      'https://api.github.com/repos/$_repo/releases/latest';
  static const _headers = {
    'Accept': 'application/vnd.github+json',
    'X-GitHub-Api-Version': '2022-11-28',
    'User-Agent': 'BRO-chat-app',
  };

  /// Fetch the latest stable release (GitHub's `/releases/latest` already
  /// excludes drafts and prereleases).
  ///
  /// [ifNoneMatch] carries a previously seen ETag; a 304 response yields null.
  ///
  /// Throws [UpdateRateLimited] on 403/429 (preserving `Retry-After`),
  /// [UpdateOffline] on transport errors meaning "no connection", and
  /// [GitHubReleaseException] for other unusable responses.
  Future<ReleaseWithAssets?> fetchLatest({
    String? ifNoneMatch,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final uri = Uri.parse(_latestUrl);
    final headers = <String, String>{..._headers};
    if (ifNoneMatch != null && ifNoneMatch.isNotEmpty) {
      headers['If-None-Match'] = ifNoneMatch;
    }

    final http.Response response;
    try {
      response = await _client.get(uri, headers: headers).timeout(timeout);
    } on Exception {
      // Transport failure (socket, TLS handshake, connection reset) = offline.
      throw const UpdateOffline('Unable to reach the update server.');
    }

    if (response.statusCode == 304) return null;

    if (response.statusCode == 403 || response.statusCode == 429) {
      throw UpdateRateLimited(
        retryAfter: _parseRetryAfter(
          response.headers['retry-after'] ?? response.headers['Retry-After'],
        ),
      );
    }

    if (response.statusCode != 200) {
      throw GitHubReleaseException(
        'GitHub Releases returned HTTP ${response.statusCode}.',
      );
    }

    final Map<String, dynamic> json;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Release response was not a JSON object.');
      }
      json = decoded;
    } on FormatException catch (e) {
      throw GitHubReleaseException('Release response was malformed: ${e.message}');
    }

    final assets = <Map<String, dynamic>>[];
    final rawAssets = json['assets'];
    if (rawAssets is List) {
      for (final asset in rawAssets) {
        if (asset is Map) assets.add(Map<String, dynamic>.from(asset));
      }
    }

    return ReleaseWithAssets(
      release: parseRelease(json),
      assets: assets,
      etag: response.headers['etag'],
    );
  }

  static Duration? _parseRetryAfter(String? raw) {
    if (raw == null) return null;
    final seconds = int.tryParse(raw.trim());
    if (seconds != null) return Duration(seconds: seconds);
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return null;
    final delta = parsed.difference(DateTime.now());
    return delta.isNegative ? Duration.zero : delta;
  }

  /// Validates and extracts the fields the updater needs from a release object.
  ///
  /// Public so the coordinator can decode cached metadata with the same
  /// validation rules.
  static AppRelease parseRelease(Map<String, dynamic> json) {
    final rawTag = json['tag_name'];
    if (rawTag is! String || rawTag.trim().isEmpty) {
      throw const GitHubReleaseException('Release is missing a tag name.');
    }
    final tag = rawTag.trim();
    if (!_looksLikeSemver(tag)) {
      throw GitHubReleaseException('Release tag is not valid semver: "$tag".');
    }
    final name = json['name'] is String &&
            (json['name'] as String).trim().isNotEmpty
        ? (json['name'] as String).trim()
        : tag;
    final notes = json['body'] is String ? json['body'] as String : '';
    final publishedAt = json['published_at'] is String
        ? DateTime.tryParse(json['published_at'] as String)
        : null;
    final htmlUrl =
        json['html_url'] is String ? json['html_url'] as String : null;

    return AppRelease(
      tag: tag,
      name: name,
      notes: notes,
      publishedAt: publishedAt,
      htmlUrl: htmlUrl,
    );
  }

  /// Accepts `v1.2.3` / `1.2.3` with an optional prerelease/build suffix.
  static bool _looksLikeSemver(String tag) {
    final core =
        tag.replaceFirst(RegExp(r'^[vV]'), '').split('+').first;
    return RegExp(r'^(\d+)\.(\d+)\.(\d+)(?:-[0-9A-Za-z.-]+)?$')
        .hasMatch(core);
  }
}

/// Throttled result: an automatic check was skipped because it is not yet due.
///
/// Distinct from [UpToDate] so callers never claim "up to date" from a skipped
/// check. Callers that hold cached metadata may still surface an
/// [UpdateAvailable] from that cache.
class UpToDateThrottled extends UpdateCheckResult {
  const UpToDateThrottled();
}