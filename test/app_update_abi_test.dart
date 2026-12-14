import 'package:bro_chat/services/updates/app_update.dart';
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
}