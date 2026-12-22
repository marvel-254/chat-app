import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'apk_downloader.dart';
import 'apk_selection.dart';
import 'update_check_client.dart';
import 'update_check_coordinator.dart';

/// Checks GitHub Releases for a newer signed APK than this build.
/// Downloads are verified against the release asset digest and an APK/ZIP
/// header before the Android installer is invoked.
class AppUpdate {
  static const _repo = 'marvel-254/chat-app';
  static const _seenKey = 'app_update_seen_tag';
  static const _snoozedTagKey = 'app_update_snoozed_tag';
  static const _snoozedUntilKey = 'app_update_snoozed_until';
  static const _lastCheckKey = 'app_update_last_check_ts';
  static const checkInterval = Duration(hours: 6);

  /// Public fallback release page for the app (used when a release omits html_url).
  static const releasesUrl = 'https://github.com/$_repo/releases/latest';

  static const _channel = MethodChannel('com.omixsystems.pulsechat/app_update');
  static const _maxRedirectHosts = <String>[
    'github.com',
    'api.github.com',
  ];

  /// Human-readable reason for the last failed update operation. The progress
  /// dialog uses this instead of a generic failure message.
  static String? lastError;

  static const _sectigoRootE46Pem = '''
-----BEGIN CERTIFICATE-----
MIICOjCCAcGgAwIBAgIQQvLM2htpN0RfFf51KBC49DAKBggqhkjOPQQDAzBfMQsw
CQYDVQQGEwJHQjEYMBYGA1UEChMPU2VjdGlnbyBMaW1pdGVkMTYwNAYDVQQDEy1T
ZWN0aWdvIFB1YmxpYyBTZXJ2ZXIgQXV0aGVudGljYXRpb24gUm9vdCBFNDYwHhcN
MjEwMzIyMDAwMDAwWhcNNDYwMzIxMjM1OTU5WjBfMQswCQYDVQQGEwJHQjEYMBYG
A1UEChMPU2VjdGlnbyBMaW1pdGVkMTYwNAYDVQQDEy1TZWN0aWdvIFB1YmxpYyBT
ZXJ2ZXIgQXV0aGVudGljYXRpb24gUm9vdCBFNDYwdjAQBgcqhkjOPQIBBgUrgQQA
IgNiAAR2+pmpbiDt+dd34wc7qNs9Xzjoq1WmVk/WSOrsfy2qw7LFeeyZYX8QeccC
WvkEN/U0NSt3zn8gj1KjAIns1aeibVvjS5KToID1AZTc8GgHHs3u/iVStSBDHBv+
6xnOQ6OjQjBAMB0GA1UdDgQWBBTRItpMWfFLXyY4qp3W7usNw/upYTAOBgNVHQ8B
Af8EBAMCAYYwDwYDVR0TAQH/BAUwAwEB/zAKBggqhkjOPQQDAwNnADBkAjAn7qRa
qCG76UeXlImldCBteU/IvZNeWBj7LRoAasm4PdCkT0RHlAFWovgzJQxC36oCMB3q
4S6ILuH5px0CMk7yn2xVdOOurvulGu7t0vzCAxHrRVxgED1cf5kDW21USAGKcw==
-----END CERTIFICATE-----
''';

  static const _sectigoRootR46Pem = '''
-----BEGIN CERTIFICATE-----
MIIFijCCA3KgAwIBAgIQdY39i658BwD6qSWn4cetFDANBgkqhkiG9w0BAQwFADBf
MQswCQYDVQQGEwJHQjEYMBYGA1UEChMPU2VjdGlnbyBMaW1pdGVkMTYwNAYDVQQD
Ey1TZWN0aWdvIFB1YmxpYyBTZXJ2ZXIgQXV0aGVudGljYXRpb24gUm9vdCBSNDYw
HhcNMjEwMzIyMDAwMDAwWhcNNDYwMzIxMjM1OTU5WjBfMQswCQYDVQQGEwJHQjEY
MBYGA1UEChMPU2VjdGlnbyBMaW1pdGVkMTYwNAYDVQQDEy1TZWN0aWdvIFB1Ymxp
YyBTZXJ2ZXIgQXV0aGVudGljYXRpb24gUm9vdCBSNDYwggIiMA0GCSqGSIb3DQEB
AQUAA4ICDwAwggIKAoICAQCTvtU2UnXYASOgHEdCSe5jtrch/cSV1UgrJnwUUxDa
ef0rty2k1Cz66jLdScK5vQ9IPXtamFSvnl0xdE8H/FAh3aTPaE8bEmNtJZlMKpnz
SDBh+oF8HqcIStw+KxwfGExxqjWMrfhu6DtK2eWUAtaJhBOqbchPM8xQljeSM9xf
iOefVNlI8JhD1mb9nxc4Q8UBUQvX4yMPFF1bFOdLvt30yNoDN9HWOaEhUTCDsG3X
ME6WW5HwcCSrv0WBZEMNvSE6Lzzpng3LILVCJ8zab5vuZDCQOc2TZYEhMbUjUDM3
IuM47fgxMMxF/mL50V0yeUKH32rMVhlATc6qu/m1dkmU8Sf4kaWD5QazYw6A3OAS
VYCmO2a0OYctyPDQ0RTp5A1NDvZdV3LFOxxHVp3i1fuBYYzMTYCQNFu31xR13NgE
SJ/AwSiItOkcyqex8Va3e0lMWeUgFaiEAin6OJRpmkkGj80feRQXEgyDet4fsZfu
+Zd4KKTIRJLpfSYFplhym3kT2BFfrsU4YjRosoYwjviQYZ4ybPUHNs2iTG7sijbt
8uaZFURww3y8nDnAtOFr94MlI1fZEoDlSfB1D++N6xybVCi0ITz8fAr/73trdf+L
HaAZBav6+CuBQug4urv7qv094PPK306Xlynt8xhW6aWWrL3DkJiy4Pmi1KZHQ3xt
zwIDAQABo0IwQDAdBgNVHQ4EFgQUVnNYZJX5khqwEioEYnmhQBWIIUkwDgYDVR0P
AQH/BAQDAgGGMA8GA1UdEwEB/wQFMAMBAf8wDQYJKoZIhvcNAQEMBQADggIBAC9c
mTz8Bl6MlC5w6tIyMY208FHVvArzZJ8HXtXBc2hkeqK5Duj5XYUtqDdFqij0lgVQ
YKlJfp/imTYpE0RHap1VIDzYm/EDMrraQKFz6oOht0SmDpkBm+S8f74TlH7Kph52
gDY9hAaLMyZlbcp+nv4fjFg4exqDsQ+8FxG75gbMY/qB8oFM2gsQa6H61SilzwZA
Fv97fRheORKkU55+MkIQpiGRqRxOF3yEvJ+M0ejf5lG5Nkc/kLnHvALcWxxPDkjB
JYOcCj+esQMzEhonrPcibCTRAUH4WAP+JWgiH5paPHxsnnVI84HxZmduTILA7rpX
DhjvLpr3Etiga+kFpaHpaPi8TD8SHkXoUsCjvxInebnMMTzD9joiFgOgyY9mpFui
TdaBJQbpdqQACj7LzTWb4OE4y2BThihCQRxEV+ioratF4yUQvNs+ZUH7G6aXD+u5
dHn5HrwdVw1Hr8Mvn4dGp+smWg9WY7ViYG4A++MnESLn/pmPNPW56MORcr3Ywx65
LvKRRFHQV80MNNVIIb/bE/FmJUNS0nAiNs2fxBx1IK1jcmMGDw4nztJqDby1ORrp
0XZ60Vzk50lJLVU3aPAaOpg+VBeHVOmmJ1CJeyAvP/+/oYtKR5j/K3tJPsMpRmAY
QqszKbrAKbkTidOIijlBO8n9pu0f9GBj39ItVQGL
-----END CERTIFICATE-----
''';

  static SecurityContext? _pinnedContextCache;

  /// Parse `v1.4.5` or `1.4.5+21` into comparable numbers.
  static List<int>? parseVersion(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '');
    if (cleaned.isEmpty) return null;
    final core = cleaned.split('+').first;
    final parts = core.split(RegExp(r'[.-]'));
    if (parts.isEmpty || parts.length > 6) return null;
    final numbers = <int>[];
    for (final part in parts) {
      final match = RegExp(r'^\d+').firstMatch(part.trim());
      if (match == null) return null;
      numbers.add(int.tryParse(match.group(0)!) ?? -1);
    }
    if (numbers.any((value) => value < 0)) return null;
    while (numbers.length < 3) {
      numbers.add(0);
    }
    return numbers;
  }

  /// True when [candidate] is a higher semantic version than [current].
  static bool isNewer(String candidate, String current) {
    final a = parseVersion(candidate);
    final b = parseVersion(current);
    if (a == null || b == null) return false;
    final length = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < length; i++) {
      final left = i < a.length ? a[i] : 0;
      final right = i < b.length ? b[i] : 0;
      if (left > right) return true;
      if (left < right) return false;
    }
    return false;
  }

  static String _sha256Hex(List<int> bytes) {
    final digest = SHA256Digest();
    final output = Uint8List(digest.digestSize);
    final input = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    digest.update(input, 0, input.length);
    digest.doFinal(output, 0);
    return output.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }

  static String? verifyApkHeader(List<int> bytes) {
    // Delegates to the downloader so there is one APK-header check.
    return verifyApkHeaderBytes(bytes);
  }

  /// Verifies [actualHex] against [expectedDigest].
  ///
  /// Unlike the legacy permissive check, a missing or malformed digest is
  /// treated as a hard failure, so a corrupt or absent checksum can never
  /// silently pass. Callers that genuinely have no digest (e.g. a future
  /// non-stable channel) must call [verifySha256Lenient] instead.
  static String? verifySha256(String actualHex, String? expectedDigest) {
    return verifySha256Hex(actualHex, expectedDigest);
  }

  /// Lenient digest check that accepts a null/malformed expected digest by
  /// returning null (the header check still applies). Used only by callers
  /// that are intentionally outside the stable strictness policy.
  static String? verifySha256Lenient(String actualHex, String? expectedDigest) {
    final expected = expectedDigest?.trim().toLowerCase();
    if (expected == null ||
        !expected.startsWith('sha256:') ||
        expected.length != 71) {
      return null;
    }
    final announced = expected.substring(7);
    if (RegExp(r'^[0-9a-f]{64}$').hasMatch(announced) &&
        actualHex == announced) {
      return null;
    }
    return 'The update did not match the checksum published on GitHub.';
  }

  /// Returns null when [bytes] match the announced digest, otherwise an error.
  /// Requires a valid digest (strict); see [verifySha256Lenient] otherwise.
  static String? verifyDigest(List<int> bytes, String? expectedDigest) {
    final headerError = verifyApkHeader(bytes);
    if (headerError != null) return headerError;
    return verifySha256(_sha256Hex(bytes), expectedDigest);
  }

  static String? get _githubToken {
    const defined = String.fromEnvironment('GITHUB_TOKEN');
    if (defined.trim().isNotEmpty) return defined.trim();
    if (kIsWeb) return null;
    try {
      final value = Platform.environment['GITHUB_TOKEN']?.trim();
      return value == null || value.isEmpty ? null : value;
    } catch (_) {
      return null;
    }
  }

  static Map<String, String> _githubHeaders() {
    final headers = <String, String>{
      'Accept': 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      'User-Agent': 'BRO-chat-app',
    };
    final token = _githubToken;
    if (token != null) headers['Authorization'] = 'Bearer $token';
    return headers;
  }

  static bool _isTrustedDownloadHost(String host) {
    final value = host.toLowerCase();
    return _maxRedirectHosts.contains(value) ||
        value.endsWith('.github.com') ||
        value.endsWith('.githubusercontent.com');
  }

  static SecurityContext _pinnedContext() {
    final existing = _pinnedContextCache;
    if (existing != null) return existing;
    final context = SecurityContext(withTrustedRoots: false);
    context.setTrustedCertificatesBytes(utf8.encode(_sectigoRootE46Pem));
    context.setTrustedCertificatesBytes(utf8.encode(_sectigoRootR46Pem));
    _pinnedContextCache = context;
    return context;
  }

  static Future<ConnectionTask<Socket>> _pinnedGithubConnect(
    Uri uri,
    String? proxyHost,
    int? proxyPort,
  ) async {
    if (proxyHost != null || proxyPort != null) {
      throw const SocketException(
          'Proxies are not supported for update checks.');
    }
    if (uri.scheme != 'https' || uri.host != 'api.github.com') {
      throw const SocketException('Unexpected update host.');
    }
    final task = await SecureSocket.startConnect(
      uri.host,
      uri.port,
      context: _pinnedContext(),
    );
    return ConnectionTask.fromSocket<Socket>(task.socket, task.cancel);
  }

  static Future<String?> _fetchLatestReleaseBody() async {
    final uri = Uri.parse(
      'https://api.github.com/repos/$_repo/releases/latest',
    );
    if (kIsWeb) {
      final response = await http
          .get(uri, headers: _githubHeaders())
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;
      return response.body;
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..findProxy = ((_) => 'DIRECT')
      ..connectionFactory = _pinnedGithubConnect;
    try {
      final request = await client.getUrl(uri);
      _githubHeaders().forEach(request.headers.set);
      final response = await request.close();
      if (response.statusCode != 200) return null;
      return await response.transform(utf8.decoder).join();
    } finally {
      client.close(force: true);
    }
  }

  /// An HTTP client that pins the GitHub API certificate via [AppUpdate]'s
  /// pinned [SecurityContext], so the coordinator path keeps the same TLS
  /// guarantees as the legacy direct fetch.
  static http.Client _pinnedHttpClient() {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..findProxy = ((_) => 'DIRECT')
      ..connectionFactory = _pinnedGithubConnect;
    return IOClient(client);
  }

  static GitHubReleaseClient? _coordinatorClient;
  static UpdateCheckCoordinator? _coordinator;

  /// Lazily constructed singleton coordinator (6h throttle, ETag/304,
  /// in-flight dedup, offline/rate-limit/error states). [prefs] must already
  /// be initialized (see [_prefsOnce]).
  static UpdateCheckCoordinator buildCoordinator(SharedPreferences prefs) {
    _coordinatorClient ??= GitHubReleaseClient(client: _pinnedHttpClient());
    return _coordinator ??= UpdateCheckCoordinator(
      client: _coordinatorClient!,
      prefs: prefs,
    );
  }

  /// Run an update check through the coordinator, resolving the ABI-specific
  /// APK. Returns a [CoordinatedCheck] that distinguishes up-to-date, throttled,
  /// offline, rate-limited, ambiguous/incompatible APK and hard errors.
  ///
  /// [force] bypasses the throttle (explicit user action, e.g. Settings "Check").
  static Future<CoordinatedCheck> checkWithCoordinator({
    required String currentVersion,
    bool force = false,
  }) async {
    final prefs = await _prefsOnce();
    final deviceAbi = await resolveDeviceAbi();
    return buildCoordinator(prefs).checkWithAssets(
      currentVersion: currentVersion,
      deviceAbi: deviceAbi,
      force: force,
    );
  }

  static SharedPreferences? _sharedPrefs;

  /// Ensure [SharedPreferences] is initialized and cache it for the coordinator.
  static Future<SharedPreferences> _prefsOnce() async {
    _sharedPrefs ??= await SharedPreferences.getInstance();
    return _sharedPrefs!;
  }

  /// Check if a newer release exists and return its info.
  static Future<AppUpdateInfo?> latestNewerThan(String currentVersion) async {
    if (parseVersion(currentVersion) == null) return null;
    try {
      final body = await _fetchLatestReleaseBody();
      if (body == null) return null;
      final json = jsonDecode(body);
      if (json is! Map<String, dynamic>) return null;
      final tag = (json['tag_name'] as String? ?? '').trim();
      if (!isNewer(tag, currentVersion)) return null;
      final deviceAbi = await resolveDeviceAbi();
      final selection = selectApk(json['assets'], deviceAbi);
      final String? apk;
      String? digest;
      if (selection is ApkChosen) {
        apk = selection.url;
        // Strict: a stable release must publish a valid SHA-256, otherwise we
        // cannot guarantee the artifact and will not offer it for install.
        digest = normalizeAssetDigest(selection.digest);
        if (digest == null) return null;
      } else {
        // Ambiguous or incompatible: no safe artifact, refuse silently (the
        // update coordinator reports the release but the dialog explains why
        // this device cannot install it).
        return null;
      }
      return AppUpdateInfo(
        tag: tag.startsWith('v') ? tag : 'v$tag',
        name: json['name'] as String? ?? tag,
        notes: json['body'] as String? ?? '',
        htmlUrl: json['html_url'] as String? ??
            'https://github.com/$_repo/releases/latest',
        apkUrl: apk,
        expectedSha256: digest,
      );
    } on TimeoutException {
      debugPrint('AppUpdate: GitHub release check timed out.');
      return null;
    } on HandshakeException {
      debugPrint('AppUpdate: GitHub API certificate pin validation failed.');
      return null;
    } on SocketException {
      debugPrint(
          'AppUpdate: GitHub release check could not reach the network.');
      return null;
    } on HttpException {
      debugPrint('AppUpdate: GitHub release check failed at the HTTP layer.');
      return null;
    } on FormatException {
      debugPrint('AppUpdate: GitHub release response was malformed.');
      return null;
    } catch (e) {
      debugPrint('AppUpdate: GitHub release check failed: $e');
      return null;
    }
  }

  /// Select an APK asset matching [deviceAbi], reporting ambiguity/incompatibility.
  ///
  /// Thin wrapper over [selectApk] in `apk_selection.dart`; returns a
  /// `(url, digest)` pair for the best choice, or null when there is no usable
  /// APK. Use [selectApk] directly when the UI needs the precise reason.
  static (String, String?)? selectApkAsset(
      Object? rawAssets, String? deviceAbi) {
    final selection = selectApk(rawAssets, deviceAbi);
    return switch (selection) {
      ApkChosen(:final url, :final digest) => (url, digest),
      ApkAmbiguous() || ApkIncompatible() => _bestEffortApk(rawAssets),
    };
  }

  /// Last-resort first-APK pick used only by the compatibility wrapper so
  /// existing callers keep working; the strict path is [selectApk].
  static (String, String?)? _bestEffortApk(Object? rawAssets) {
    final asset = firstApkAsset(rawAssets);
    if (asset == null) return null;
    return (asset['browser_download_url'] as String, asset['digest'] as String?);
  }

  /// Resolve the Android device ABI (e.g. `arm64-v8a`).
  ///
  /// Web and desktop return null (no APK install path). On Android this asks
  /// the platform side for `Build.SUPPORTED_ABIS`; failures fall back to the
  /// native bits from `Platform.version` and finally to `arm64-v8a`.
  static Future<String?> resolveDeviceAbi() async {
    if (!Platform.isAndroid) return null;
    try {
      final abis = await _channel.invokeMethod<List<dynamic>?>('supportedAbis');
      if (abis != null && abis.isNotEmpty && abis.first is String) {
        return abis.first as String;
      }
    } catch (_) {
      // Fall through to the heuristics below.
    }
    // Fall back to a native-bits hint when the platform channel is unavailable.
    final bits = Platform.version.toLowerCase();
    if (bits.contains('aarch64') || bits.contains('arm64')) return 'arm64-v8a';
    if (bits.contains('armv7') || bits.contains('armeabi')) {
      return 'armeabi-v7a';
    }
    if (bits.contains('x86_64') || bits.contains('amd64')) return 'x86_64';
    if (bits.contains('x86')) return 'x86';
    // Most current devices are 64-bit ARM; still better than a wrong match.
    return 'arm64-v8a';
  }

  static Future<void> _markChecked() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_lastCheckKey, DateTime.now().millisecondsSinceEpoch);
  }

  static Future<bool> _shouldCheck() async {
    final prefs = await SharedPreferences.getInstance();
    final lastMs = prefs.getInt(_lastCheckKey) ?? 0;
    final last = DateTime.fromMillisecondsSinceEpoch(lastMs);
    return DateTime.now().difference(last) >= checkInterval;
  }

  /// Download, verify and hand an APK to the Android installer.
  /// Returns the path to the verified file, or null on failure.
  static Future<String?> downloadAndInstall({
    required String apkUrl,
    required ProgressCallback onProgress,
    String? expectedSha256,
  }) async {
    lastError = null;
    final uri = Uri.tryParse(apkUrl);
    if (uri == null ||
        uri.scheme != 'https' ||
        !_isTrustedDownloadHost(uri.host)) {
      lastError = 'The update download address is not a trusted GitHub host.';
      return null;
    }

    final client = http.Client();
    try {
      final dir = await getApplicationDocumentsDirectory();
      final updates = Directory('${dir.path}/updates');
      await updates.create(recursive: true);
      final file = File('${updates.path}/bro_update.apk');
      final part = File('${file.path}.part');

      // The downloader owns the wire protocol: resume via Range, 206
      // Content-Range validation, 200-during-resume restart, 416 clean
      // discard, size cap, and digest/ZIP-header verification. Transient
      // failures preserve the partial so the next attempt resumes.
      final downloadOutcome = await downloadApk(
        client: client,
        uri: uri,
        partPath: part.path,
        finalPath: file.path,
        expectedSha256: expectedSha256,
        onProgress: onProgress,
      );
      switch (downloadOutcome) {
        case DownloadCompleted():
          break;
        case DownloadFailed(:final message, :final discardPartial):
          lastError = message;
          if (discardPartial) {
            try {
              if (await part.exists()) await part.delete();
            } catch (_) {}
          }
          return null;
        case DownloadResumableFailure(:final message):
          lastError = message;
          return null;
      }

      // Post-download: signature verification (Android) or web handoff.
      if (Platform.isAndroid) {
        final signatureOk = await _channel.invokeMethod<bool?>(
                'verifyApkSignature', {'path': file.path}) ??
            false;
        if (!signatureOk) {
          lastError = 'The update signature does not match this app.';
          await file.delete();
          return null;
        }
        try {
          final success = await _channel
                  .invokeMethod<bool?>('installApk', {'path': file.path}) ??
              false;
          if (success) return file.path;
          lastError = 'The Android installer did not start.';
        } on PlatformException catch (e) {
          if (e.code == 'INSTALL_PERMISSION_REQUIRED') {
            lastError =
                'Allow BRO to install unknown apps, then try the update again.';
          } else {
            lastError = e.message ?? 'The Android installer failed.';
          }
          return null;
        }
      }

      final fileUri = Uri.file(file.path);
      if (await canLaunchUrl(fileUri)) {
        await launchUrl(fileUri, mode: LaunchMode.externalApplication);
        return file.path;
      }
      lastError = 'No app is available to open the downloaded update.';
      return null;
    } on TimeoutException {
      lastError = 'The update download timed out. It will resume next time.';
      return null;
    } on HandshakeException {
      lastError = 'The update server certificate could not be verified.';
      return null;
    } on SocketException {
      lastError = 'The update download could not reach the network.';
      return null;
    } on HttpException {
      lastError = 'The update download failed at the HTTP layer.';
      return null;
    } on FileSystemException {
      lastError = 'The update could not be saved on this device.';
      return null;
    } catch (e) {
      lastError = 'The update could not be downloaded or verified.';
      debugPrint('AppUpdate download error: $e');
      return null;
    } finally {
      client.close();
    }
  }

  /// Show the update dialog with download progress.
  static Future<void> promptIfNeeded({
    required BuildContext context,
    required String currentVersion,
    AppUpdateInfo? latest,
    bool forcePrompt = false,
  }) async {
    final info = latest ?? await latestNewerThan(currentVersion);
    if (info == null || !context.mounted) return;

    final prefs = await SharedPreferences.getInstance();
    if (!forcePrompt && prefs.getString(_seenKey) == info.tag) return;
    final snoozedUntil = prefs.getInt(_snoozedUntilKey) ?? 0;
    if (!forcePrompt &&
        prefs.getString(_snoozedTagKey) == info.tag &&
        DateTime.now().millisecondsSinceEpoch < snoozedUntil) {
      return;
    }
    if (!context.mounted) return;

    final notesPreview = info.notes.length > 200
        ? '${info.notes.substring(0, 200)}...'
        : info.notes;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.system_update, size: 48),
        title: Text('${info.name} is ready'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                kIsWeb
                    ? 'A newer version of the BRO web app is available. Refresh to load the latest features and fixes.'
                    : 'A new version of BRO is available. Update now for the latest features and fixes.',
              ),
              if (notesPreview.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('What\'s new:',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                SelectableText(notesPreview,
                    style: const TextStyle(fontSize: 13)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Remind me later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(kIsWeb ? 'Refresh web app' : 'Update now'),
          ),
        ],
      ),
    );

    await _markChecked();
    if (confirmed != true) {
      // Remind again tomorrow if this release is still current.
      await prefs.setString(_snoozedTagKey, info.tag);
      await prefs.setInt(
        _snoozedUntilKey,
        DateTime.now().add(const Duration(hours: 24)).millisecondsSinceEpoch,
      );
      return;
    }
    if (!context.mounted) return;

    if (kIsWeb) {
      final reloaded = await launchUrl(
        Uri.base,
        webOnlyWindowName: '_self',
      );
      if (reloaded) await prefs.setString(_seenKey, info.tag);
      return;
    }

    if (info.apkUrl == null) {
      // Never try to "install" the HTML release page.
      final uri = Uri.tryParse(info.htmlUrl);
      if (uri != null) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      await prefs.setString(_seenKey, info.tag);
      return;
    }

    final installed = await showDialog<String?>(
      context: context,
      barrierDismissible: false,
      builder: (_) => UpdateProgressDialog(info: info),
    );
    // Only suppress future prompts after a successful hand-off to the
    // installer; a failed download should be retried on the next launch.
    if (installed != null) await prefs.setString(_seenKey, info.tag);
  }

  /// Check for a release from Settings and show a notice or update prompt.
  ///
  /// Uses the coordinator so the user gets an accurate reason when a check can
  /// not complete (offline / rate-limited) or when this device has no compatible
  /// APK (ambiguous split, missing ABI, or an unverifiable artifact), instead of
  /// a misleading "up to date".
  static Future<void> checkNow({
    required BuildContext context,
    required String currentVersion,
  }) async {
    if (parseVersion(currentVersion) == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Update checks are available in release builds.'),
        ),
      );
      return;
    }
    final result = await checkWithCoordinator(
      currentVersion: currentVersion,
      force: true,
    );
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    switch (result) {
      case CoordinatedUpToDate():
        messenger.showSnackBar(
          const SnackBar(content: Text('BRO is up to date.')),
        );
      case CoordinatedThrottled():
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Already checked recently. Try again shortly.'),
          ),
        );
      case CoordinatedOffline():
        messenger.showSnackBar(
          const SnackBar(
            content: Text('No internet connection. Check your network and try again.'),
          ),
        );
      case CoordinatedRateLimited():
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'GitHub rate-limited the update check.'
              '${result.retryAfter == null ? '' : ' Try again in ${result.retryAfter!.inMinutes} min.'}',
            ),
          ),
        );
      case CoordinatedError(:final message):
        // Distinguish "no compatible APK for this device" from a generic failure.
        final noArtifact = message.contains('No APK build') ||
            message.contains('ambiguous') ||
            message.contains('without APK assets');
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              noArtifact
                  ? 'This device has no compatible build in the latest release.'
                  : message,
            ),
          ),
        );
      case CoordinatedAvailable():
        final info = coordinatedToInfo(result);
        if (info == null) {
          messenger.showSnackBar(
            const SnackBar(
              content: Text('This device has no compatible build in the latest release.'),
            ),
          );
          return;
        }
        await promptIfNeeded(
          context: context,
          currentVersion: currentVersion,
          latest: info,
          forcePrompt: true,
        );
    }
  }

  /// Map a coordinated result to the dialog payload, or null when the device
  /// cannot install the release (ambiguous/incompatible APK or missing digest).
  static AppUpdateInfo? coordinatedToInfo(CoordinatedCheck result) {
    if (result is! CoordinatedAvailable) return null;
    final selection = result.selection;
    if (selection is! ApkChosen) return null;
    final digest = selection.digest;
    if (digest == null) return null;
    return AppUpdateInfo(
      tag: result.release.tag,
      name: result.release.name,
      notes: result.release.notes,
      htmlUrl: result.release.htmlUrl ?? releasesUrl,
      apkUrl: selection.url,
      expectedSha256: digest,
    );
  }

  /// Check periodically; the caller decides when to present any update.
  static Future<AppUpdateInfo?> backgroundCheck(String currentVersion) async {
    if (!await _shouldCheck()) return null;
    final info = await latestNewerThan(currentVersion);
    if (info != null) await _markChecked();
    return info;
  }
}

class UpdateProgressDialog extends StatefulWidget {
  const UpdateProgressDialog({super.key, required this.info});

  final AppUpdateInfo info;

  @override
  State<UpdateProgressDialog> createState() => _UpdateProgressDialogState();
}

class _UpdateProgressDialogState extends State<UpdateProgressDialog> {
  double _progress = 0;
  bool _done = false;
  String? _error;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    if (_started) return;
    _started = true;
    final path = await AppUpdate.downloadAndInstall(
      apkUrl: widget.info.apkUrl!,
      expectedSha256: widget.info.expectedSha256,
      onProgress: (progress, _, __) {
        if (!mounted) return;
        setState(() => _progress = progress);
      },
    );
    if (!mounted) return;
    setState(() {
      if (path == null) {
        _error = AppUpdate.lastError ??
            'The update could not be downloaded or verified. '
                'Please try again later.';
      } else {
        _done = true;
      }
    });
    await Future<void>.delayed(const Duration(seconds: 1));
    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop(path);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Updating BRO'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: _done ? null : _progress.clamp(0.0, 1.0),
          ),
          const SizedBox(height: 12),
          Text(
            _error ?? (_done ? 'Installing...' : 'Downloading update...'),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          const Text('Do not close the app during update.',
              style: TextStyle(fontSize: 12, color: Colors.grey)),
        ],
      ),
      actions: [
        if (_error != null)
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
      ],
    );
  }
}

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.tag,
    required this.name,
    required this.notes,
    required this.htmlUrl,
    this.apkUrl,
    this.expectedSha256,
  });

  final String tag;
  final String name;
  final String notes;
  final String htmlUrl;
  final String? apkUrl;
  final String? expectedSha256;
}

/// Callback signature for download progress.
/// [progress] is 0.0–1.0, or -1 if total size is unknown.
/// [downloaded] and [total] are byte counts.
typedef ProgressCallback = void Function(
    double progress, int downloaded, int total);
