import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bro_chat/services/update_check_client.dart';
import 'package:bro_chat/services/update_check_coordinator.dart';
import 'package:bro_chat/services/apk_selection.dart';

typedef Handler = FutureOr<http.Response> Function(http.Request request);

/// Builds a coordinator with a mocked HTTP client and an in-memory prefs store.
class Harness {
  Harness._(this.coordinator, this.prefs, this.calls, this._nowBox);

  final UpdateCheckCoordinator coordinator;
  final SharedPreferences prefs;
  final List<int> calls;
  final List<DateTime> _nowBox;

  /// Fake clock; mutate via [advance] so the coordinator sees the change.
  DateTime get now => _nowBox.single;

  static Future<Harness> create(
    Handler handler, {
    DateTime? start,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final calls = <int>[];
    final nowBox = <DateTime>[start ?? DateTime.utc(2026, 1, 1, 12)];
    final client = MockClient((request) async {
      calls.add(1);
      return handler(request);
    });
    final coordinator = UpdateCheckCoordinator(
      client: GitHubReleaseClient(client: client),
      prefs: prefs,
      now: () => nowBox.single,
    );
    return Harness._(coordinator, prefs, calls, nowBox);
  }

  void advance(Duration d) => _nowBox[0] = _nowBox[0].add(d);
}

class MockClient extends http.BaseClient {
  MockClient(this._handler);

  final Handler _handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await _handler(http.Request(
      request.method,
      request.url,
    )..headers.addAll(request.headers));
    return http.StreamedResponse(
      Stream.value(utf8.encode(response.body)),
      response.statusCode,
      headers: response.headers,
      contentLength: response.bodyBytes.length,
      request: request,
    );
  }
}

Map<String, dynamic> _releaseJson(String tag) => {
      'tag_name': tag,
      'name': 'BRO $tag',
      'body': 'Notes for $tag',
      'published_at': '2026-01-01T00:00:00Z',
      'html_url':
          'https://github.com/marvel-254/chat-app/releases/tag/$tag',
      'assets': [
        {
          'name': 'app-arm64-v8a-release.apk',
          'browser_download_url':
              'https://github.com/marvel-254/chat-app/releases/download/$tag/app-arm64-v8a-release.apk',
          'digest': 'sha256:${'a' * 64}',
          'size': 1024,
        },
      ],
    };

void main() {
  group('UpdateCheckCoordinator throttling', () {
    test('skips automatic check before the interval elapses', () async {
      final h = await Harness.create((request) => http.Response(
            jsonEncode(_releaseJson('v1.5.0')),
            200,
            headers: {'etag': '"v1-5-0"'},
          ));

      final first = await h.coordinator.check(
        currentVersion: '1.4.0',
        force: false,
      );
      expect(first, isA<UpdateAvailable>());

      final early = await h.coordinator.check(
        currentVersion: '1.4.0',
        force: false,
      );
      expect(early, isA<UpdateAvailable>());
      expect(h.calls.length, 1, reason: 'No new network call while throttled.');

      // When the cached release is NOT newer, a throttled check reports that a
      // check was skipped rather than falsely claiming "up to date".
      final h2 = await Harness.create((request) => http.Response(
            jsonEncode(_releaseJson('v1.5.0')),
            200,
            headers: {'etag': '"v1-5-0"'},
          ));
      await h2.coordinator.check(currentVersion: '1.4.0', force: false);
      final skipped = await h2.coordinator.check(
        currentVersion: '9.9.9',
        force: false,
      );
      expect(skipped, isA<UpToDateThrottled>());
      expect(h2.calls.length, 1);
    });

    test('forced check bypasses the throttle', () async {
      final h = await Harness.create((request) => http.Response(
            jsonEncode(_releaseJson('v1.5.0')),
            200,
            headers: {'etag': '"v1-5-0"'},
          ));

      await h.coordinator.check(currentVersion: '1.4.0', force: false);
      await h.coordinator.check(currentVersion: '1.4.0', force: true);
      expect(h.calls.length, 2);
    });

    test('allows an automatic check once the interval has elapsed',
        () async {
      final h = await Harness.create((request) => http.Response(
            jsonEncode(_releaseJson('v1.5.0')),
            200,
            headers: {'etag': '"v1-5-0"'},
          ));

      await h.coordinator.check(currentVersion: '9.9.9', force: false);
      h.advance(const Duration(hours: 5, minutes: 59));
      final early = await h.coordinator.check(
        currentVersion: '9.9.9',
        force: false,
      );
      expect(early, isA<UpToDateThrottled>());

      h.advance(const Duration(minutes: 2));
      final later = await h.coordinator.check(
        currentVersion: '9.9.9',
        force: false,
      );
      expect(later, isA<UpToDate>()); // current, successfully checked
      expect(h.calls.length, 2);
    });
  });

  group('UpdateCheckCoordinator deduplication', () {
    test('concurrent checks share a single in-flight request', () async {
      final h = await Harness.create((request) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return http.Response(jsonEncode(_releaseJson('v1.5.0')), 200);
      });

      final results = await Future.wait([
        h.coordinator.check(currentVersion: '1.4.0'),
        h.coordinator.check(currentVersion: '1.4.0'),
        h.coordinator.check(currentVersion: '1.4.0'),
      ]);
      expect(h.calls.length, 1, reason: 'All callers must share one request.');
      expect(results.every((r) => r is UpdateAvailable), isTrue);
    });
  });

  group('UpdateCheckCoordinator ETag / 304', () {
    test('sends the cached ETag and reuses metadata on 304', () async {
      final h = await Harness.create((request) {
        if (request.headers['If-None-Match'] == '"v1-5-0"') {
          return http.Response('', 304);
        }
        return http.Response(
          jsonEncode(_releaseJson('v1.5.0')),
          200,
          headers: {'etag': '"v1-5-0"'},
        );
      });

      final first = await h.coordinator.check(currentVersion: '1.4.0');
      expect(first, isA<UpdateAvailable>());
      expect(h.coordinator.lastEtag, '"v1-5-0"');

      // Force revalidation with the cached ETag: the handler replies 304, so
      // metadata is reused. Use an installed version equal to the release so
      // the reused metadata correctly reports UpToDate.
      final second = await h.coordinator.check(
        currentVersion: '1.5.0',
        force: true,
      );
      expect(second, isA<UpToDate>());
      expect(h.calls.length, 2);
    });
  });

  group('UpdateCheckCoordinator result states', () {
    test('rate limit maps to UpdateRateLimited and backs off', () async {
      final h = await Harness.create((request) =>
          http.Response('', 429, headers: {'retry-after': '42'}));

      final result = await h.coordinator.check(
        currentVersion: '1.4.0',
        force: true,
      );
      expect(result, isA<UpdateRateLimited>());
      expect((result as UpdateRateLimited).retryAfter,
          const Duration(seconds: 42));

      final throttled = await h.coordinator.check(
        currentVersion: '1.4.0',
        force: false,
      );
      expect(throttled, isA<UpToDateThrottled>());
    });

    test('offline network failure is UpdateOffline, not UpToDate', () async {
      final h = await Harness.create((request) async {
        throw http.ClientException('no connection');
      });

      final result =
          await h.coordinator.check(currentVersion: '1.4.0', force: true);
      expect(result, isA<UpdateOffline>());
      expect(result, isNot(isA<UpToDate>()));
    });

    test('malformed payload is UpdateError', () async {
      final h = await Harness.create((request) => http.Response('not json', 200));
      final result =
          await h.coordinator.check(currentVersion: '1.4.0', force: true);
      expect(result, isA<UpdateError>());
    });

    test('missing tag is UpdateError (invalid metadata)', () async {
      final h = await Harness.create(
        (request) => http.Response(jsonEncode({'name': 'x'}), 200),
      );
      final result =
          await h.coordinator.check(currentVersion: '1.4.0', force: true);
      expect(result, isA<UpdateError>());
    });

    test('network failure does not mark the last check time', () async {
      final h = await Harness.create((request) async {
        throw http.ClientException('offline');
      });
      await h.coordinator.check(currentVersion: '1.4.0', force: true);
      expect(h.coordinator.lastCheckMs, isNull,
          reason: 'A failed check must not be recorded as successful.');
    });
  });

  group('UpdateCheckCoordinator version selection', () {
    test('reports update for a higher core version', () async {
      final h = await Harness.create((request) =>
          http.Response(jsonEncode(_releaseJson('v1.5.0')), 200));
      final result =
          await h.coordinator.check(currentVersion: '1.9.0', force: true);
      expect(result, isA<UpToDate>()); // 1.5.0 < 1.9.0
    });

    test('reports update when the release is newer than installed',
        () async {
      final h = await Harness.create((request) =>
          http.Response(jsonEncode(_releaseJson('v1.9.1')), 200));
      final result =
          await h.coordinator.check(currentVersion: '1.9.0', force: true);
      expect(result, isA<UpdateAvailable>());
      expect((result as UpdateAvailable).release.tag, 'v1.9.1');
    });

    test('reports up to date when equal', () async {
      final h = await Harness.create((request) =>
          http.Response(jsonEncode(_releaseJson('v1.5.0')), 200));
      final result =
          await h.coordinator.check(currentVersion: '1.5.0', force: true);
      expect(result, isA<UpToDate>());
    });

    test('reports up to date when older', () async {
      final h = await Harness.create((request) =>
          http.Response(jsonEncode(_releaseJson('v1.5.0')), 200));
      final result =
          await h.coordinator.check(currentVersion: '9.9.9', force: true);
      expect(result, isA<UpToDate>());
    });

    test('prerelease suffix with same core is not newer', () async {
      final h = await Harness.create((request) =>
          http.Response(jsonEncode(_releaseJson('v1.5.1-rc.1')), 200));
      final result =
          await h.coordinator.check(currentVersion: '1.5.1', force: true);
      expect(result, isA<UpToDate>());
    });
  });

  group('UpdateCheckCoordinator checkWithAssets', () {
    Map<String, dynamic> multiReleaseJson(String tag) => {
          'tag_name': tag,
          'name': 'BRO $tag',
          'body': 'Notes',
          'published_at': '2026-01-01T00:00:00Z',
          'html_url': 'https://example.com/$tag',
          'assets': [
            {
              'name': 'app-arm64-v8a-release.apk',
              'browser_download_url': 'https://x/arm64',
              'digest': 'sha256:${'a' * 64}',
              'size': 100,
            },
            {
              'name': 'app-armeabi-v7a-release.apk',
              'browser_download_url': 'https://x/v7',
              'digest': 'sha256:${'b' * 64}',
              'size': 100,
            },
            {
              'name': 'app-x86_64-release.apk',
              'browser_download_url': 'https://x/x86',
              'digest': 'sha256:${'c' * 64}',
              'size': 100,
            },
          ],
        };

    test('selects the ABI-specific APK for the device', () async {
      final h = await Harness.create(
          (request) => http.Response(jsonEncode(multiReleaseJson('v1.5.0')), 200));
      final result = await h.coordinator.checkWithAssets(
        currentVersion: '1.4.0',
        deviceAbi: 'arm64-v8a',
        force: true,
      );
      expect(result, isA<CoordinatedAvailable>());
      final available = result as CoordinatedAvailable;
      final chosen = available.selection;
      expect(chosen, isA<ApkChosen>());
      expect((chosen as ApkChosen).url, 'https://x/arm64');
      expect(chosen.kind, ApkKind.abiSpecific);
      expect(available.release.tag, 'v1.5.0');
    });

    test('reports incompatible (not a silent wrong-ABI pick)', () async {
      final h = await Harness.create(
          (request) => http.Response(jsonEncode(multiReleaseJson('v1.5.0')), 200));
      final result = await h.coordinator.checkWithAssets(
        currentVersion: '1.4.0',
        deviceAbi: 'mips',
        force: true,
      );
      expect(result, isA<CoordinatedError>());
      expect((result as CoordinatedError).message, contains('No APK build'));
    });

    test('reports ambiguous duplicate ABI builds', () async {
      final h = await Harness.create((request) async {
        final json = multiReleaseJson('v1.5.0');
        json['assets'] = [
          {
            'name': 'app-arm64-v8a-release.apk',
            'browser_download_url': 'https://x/one',
            'digest': 'sha256:${'a' * 64}',
          },
          {
            'name': 'app-arm64-v8a-dupe.apk',
            'browser_download_url': 'https://x/two',
            'digest': 'sha256:${'b' * 64}',
          },
        ];
        return http.Response(jsonEncode(json), 200);
      });
      final result = await h.coordinator.checkWithAssets(
        currentVersion: '1.4.0',
        deviceAbi: 'arm64-v8a',
        force: true,
      );
      expect(result, isA<CoordinatedError>());
      expect((result as CoordinatedError).message, contains('ambiguous'));
    });

    test('reuses cached assets without a second network call', () async {
      final h = await Harness.create(
          (request) => http.Response(jsonEncode(multiReleaseJson('v1.5.0')), 200));
      await h.coordinator.checkWithAssets(
        currentVersion: '1.4.0',
        deviceAbi: 'arm64-v8a',
        force: true,
      );
      final callsAfterFirst = h.calls.length;
      // Throttled re-check: no network, but cached assets still resolve.
      h.advance(const Duration(hours: 1));
      final again = await h.coordinator.checkWithAssets(
        currentVersion: '1.4.0',
        deviceAbi: 'arm64-v8a',
        force: false,
      );
      expect(again, isA<CoordinatedAvailable>());
      expect(h.calls.length, callsAfterFirst,
          reason: 'A throttled check must not hit the network.');
      expect(((again as CoordinatedAvailable).selection as ApkChosen).url,
          'https://x/arm64');
    });

    test('surfaces throttled (not up-to-date) when the interval has not elapsed',
        () async {
      final h = await Harness.create(
          (request) => http.Response(jsonEncode(multiReleaseJson('v1.5.0')), 200));
      // Establish a check and stamp lastCheck with the OLD installed version.
      await h.coordinator.checkWithAssets(
        currentVersion: '1.4.0',
        deviceAbi: 'arm64-v8a',
        force: true,
      );
      // Advance only 1 hour — inside the 6h throttle window.
      h.advance(const Duration(hours: 1));
      // Now query an installed version that is not older than the cached
      // release, so the throttle cannot fall back to a cached update. The
      // throttled result must be distinct from "up to date".
      final later = await h.coordinator.checkWithAssets(
        currentVersion: '9.9.9',
        deviceAbi: 'arm64-v8a',
        force: false,
      );
      expect(later, isA<CoordinatedThrottled>());
      expect(h.calls.length, 1, reason: 'Throttled checks must not hit the network.');
    });
  });
}