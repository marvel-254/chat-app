import 'package:bro_chat/services/app_update.dart';
import 'package:bro_chat/services/apk_selection.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _asset(String name, String url, {String? digest}) => {
      'name': name,
      'browser_download_url': url,
      if (digest != null) 'digest': digest,
    };

List<Map<String, dynamic>> _splitRelease() => [
      _asset('bro_v1.7.0_arm64-v8a.apk', 'https://x/arm64',
          digest: 'sha256:${'a' * 64}'),
      _asset('bro_v1.7.0_armeabi-v7a.apk', 'https://x/armv7',
          digest: 'sha256:${'b' * 64}'),
      _asset('bro_v1.7.0_x86_64.apk', 'https://x/x86_64',
          digest: 'sha256:${'c' * 64}'),
    ];

void main() {
  group('AppUpdate.selectApkAsset', () {
    test('picks the APK matching the device ABI', () {
      final selected = AppUpdate.selectApkAsset(_splitRelease(), 'arm64-v8a');
      expect(selected, isNotNull);
      expect(selected!.$1, 'https://x/arm64');
      expect(selected.$2, 'sha256:${'a' * 64}');
    });

    test('picks armeabi-v7a for an ARMv7 device', () {
      final selected =
          AppUpdate.selectApkAsset(_splitRelease(), 'armeabi-v7a');
      expect(selected, isNotNull);
      expect(selected!.$1, 'https://x/armv7');
    });

    test('picks x86_64 for an x86_64 device', () {
      final selected = AppUpdate.selectApkAsset(_splitRelease(), 'x86_64');
      expect(selected, isNotNull);
      expect(selected!.$1, 'https://x/x86_64');
    });

    test('prefers a universal APK over the first split APK when no ABI matches', () {
      final assets = [
        ..._splitRelease(),
        _asset('bro_v1.7.0_universal.apk', 'https://x/universal',
            digest: 'sha256:${'d' * 64}'),
      ];
      final selected = AppUpdate.selectApkAsset(assets, null);
      expect(selected, isNotNull);
      expect(selected!.$1, 'https://x/universal');
    });

    test('falls back to the first APK when the ABI is unknown and no universal exists', () {
      final selected = AppUpdate.selectApkAsset(_splitRelease(), null);
      expect(selected, isNotNull);
      // Universal detection should have kept the first APK for non-ABI devices.
      final selected2 = AppUpdate.selectApkAsset(_splitRelease(), 'unknown');
      expect(selected2, isNotNull);
      expect(selected!.$1, 'https://x/arm64');
      expect(selected2!.$1, 'https://x/arm64');
    });

    test('returns null when there are no APK assets', () {
      expect(AppUpdate.selectApkAsset([], 'arm64-v8a'), isNull);
      expect(
          AppUpdate.selectApkAsset([_asset('notes.md', 'https://x/notes')],
              'arm64-v8a'),
          isNull);
    });

    test('distinguishes universal from ABI-marked names', () {
      // The universal detector should not treat arm64/x86 names as universal.
      final mixed = [
        _asset('app-release.apk', 'https://x/plain'),
        _asset('app-arm64-v8a.apk', 'https://x/arm64'),
      ];
      final selected = AppUpdate.selectApkAsset(mixed, 'arm64-v8a');
      expect(selected!.$1, 'https://x/arm64');
      final universal = AppUpdate.selectApkAsset(mixed, null);
      expect(universal!.$1, 'https://x/plain');
    });
  });

  group('AppUpdate.selectApk (strict, with reasons)', () {
    test('picks the exact ABI-specific APK', () {
      final s = selectApk(_splitRelease(), 'arm64-v8a');
      expect(s, isA<ApkChosen>());
      expect((s as ApkChosen).url, 'https://x/arm64');
      expect(s.kind, ApkKind.abiSpecific);
    });

    test('normalizes a generic arm64 name to arm64-v8a', () {
      // `arm64` alone is treated as 64-bit ARM (arm64-v8a).
      final assets = [_asset('app-arm64-release.apk', 'https://x/generic')];
      final s = selectApk(assets, 'arm64-v8a');
      expect(s, isA<ApkChosen>());
      expect((s as ApkChosen).url, 'https://x/generic');
      expect(s.kind, ApkKind.abiSpecific);
    });

    test('treats arm64 and arm64-v8a as the same ABI (ambiguous if duplicated)',
        () {
      final assets = [
        _asset('app-arm64-release.apk', 'https://x/generic'),
        _asset('app-arm64-v8a-release.apk', 'https://x/v8a'),
      ];
      expect(selectApk(assets, 'arm64-v8a'), isA<ApkAmbiguous>());
    });

    test('treats armeabi-v7a and x86_64 correctly', () {
      expect(
        (selectApk(_splitRelease(), 'armeabi-v7a') as ApkChosen).url,
        'https://x/armv7',
      );
      expect(
        (selectApk(_splitRelease(), 'x86_64') as ApkChosen).url,
        'https://x/x86_64',
      );
    });

    test('falls back to a universal APK when the ABI split is missing',
        () {
      final assets = [
        _asset('app-armeabi-v7a-release.apk', 'https://x/v7'),
        _asset('app-universal.apk', 'https://x/univ',
            digest: 'sha256:${'d' * 64}'),
      ];
      final s = selectApk(assets, 'arm64-v8a');
      expect(s, isA<ApkChosen>());
      expect((s as ApkChosen).url, 'https://x/univ');
      expect(s.kind, ApkKind.universal);
    });

    test('reports incompatible (not silent) when the ABI is absent and no universal',
        () {
      final s = selectApk(_splitRelease(), 'x86_64');
      // The split release HAS x86_64, so this should choose it; use a device
      // ABI that is genuinely absent.
      final s2 = selectApk(
        [
          _asset('app-arm64-v8a-release.apk', 'https://x/a'),
          _asset('app-armeabi-v7a-release.apk', 'https://x/v7'),
        ],
        'x86_64',
      );
      expect(s2, isA<ApkIncompatible>());
      expect((s2 as ApkIncompatible).availableAbis,
          containsAll(['arm64-v8a', 'armeabi-v7a']));
      expect(s, isA<ApkChosen>());
    });

    test('rejects ambiguous duplicate ABI assets', () {
      final assets = [
        _asset('app-arm64-v8a-release.apk', 'https://x/one'),
        _asset('app-arm64-v8a-alt.apk', 'https://x/two'),
      ];
      final s = selectApk(assets, 'arm64-v8a');
      expect(s, isA<ApkAmbiguous>());
      final ambiguous = s as ApkAmbiguous;
      expect(ambiguous.count, 2);
      expect(ambiguous.abi, 'arm64-v8a');
    });

    test('unknown ABI prefers a universal over an arbitrary split', () {
      final assets = [
        _asset('app-arm64-v8a-release.apk', 'https://x/a'),
        _asset('app-universal.apk', 'https://x/univ'),
      ];
      final s = selectApk(assets, null);
      expect(s, isA<ApkChosen>());
      expect((s as ApkChosen).url, 'https://x/univ');
    });

    test('unknown ABI with no universal falls back to the first split APK',
        () {
      final s = selectApk(_splitRelease(), null);
      expect(s, isA<ApkChosen>());
      // Deterministic: first ABI encountered.
      expect((s as ApkChosen).kind, ApkKind.abiSpecific);
    });

    test('returns incompatible when there are no APKs at all', () {
      expect(selectApk([], 'arm64-v8a'), isA<ApkIncompatible>());
      expect(
        selectApk([_asset('notes.md', 'https://x/notes')], 'arm64-v8a'),
        isA<ApkIncompatible>(),
      );
    });

    test('non-APK assets are ignored', () {
      final assets = [
        _asset('app-arm64-v8a-release.apk', 'https://x/a'),
        _asset('README.md', 'https://x/readme'),
        _asset('app-armeabi-v7a-release.apk', 'https://x/v7'),
      ];
      final s = selectApk(assets, 'armeabi-v7a');
      expect(s, isA<ApkChosen>());
      expect((s as ApkChosen).url, 'https://x/v7');
    });
  });
}