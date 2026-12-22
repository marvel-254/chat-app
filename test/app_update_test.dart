import 'dart:typed_data';

import 'package:bro_chat/services/app_update.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/digests/sha256.dart';

void main() {
  group('release version comparison', () {
    test('understands release tags and pubspec versions', () {
      expect(AppUpdate.parseVersion('v1.4.5'), [1, 4, 5]);
      expect(AppUpdate.parseVersion('1.4.5+21'), [1, 4, 5]);
      expect(AppUpdate.parseVersion(''), isNull);
      expect(AppUpdate.parseVersion('v1.4'), [1, 4, 0]);
    });

    test('promotes real releases but not same or older builds', () {
      expect(AppUpdate.isNewer('v1.4.6', '1.4.5'), isTrue);
      expect(AppUpdate.isNewer('v2.0.0', '1.9.9'), isTrue);
      expect(AppUpdate.isNewer('v1.4.5', '1.4.5'), isFalse);
      expect(AppUpdate.isNewer('v1.4.4', '1.4.5'), isFalse);
      expect(AppUpdate.isNewer('v1.4.5', ''), isFalse);
    });
  });

  group('APK verification', () {
    // A minimal APK-looking blob: ZIP signature + deterministic body.
    final apk = <int>[
      0x50,
      0x4b,
      0x03,
      0x04,
      ...List.generate(64, (i) => i % 251),
    ];
    final apkDigest =
        'sha256:${_sha256Hex(apk)}';
    const zeros = '0000000000000000000000000000000000000000000000000000000000000000';

    test('accepts an APK with a matching SHA-256', () {
      expect(AppUpdate.verifyDigest(apk, apkDigest), isNull);
    });

    test('rejects a missing or malformed digest (strict, Phase 6)', () {
      expect(AppUpdate.verifyDigest(apk, null),
          contains('missing a valid SHA-256'));
      expect(AppUpdate.verifyDigest(apk, 'sha256:not-a-digest'),
          contains('missing a valid SHA-256'));
    });

    test('rejects HTML pages and digest mismatches', () {
      expect(AppUpdate.verifyDigest(<int>[0x3c, 0x21, 0x44, 0x4f], apkDigest),
          contains('not an Android package'));
      expect(AppUpdate.verifyDigest(apk, 'sha256:$zeros'),
          contains('checksum'));
    });
  });
}

String _sha256Hex(List<int> bytes) {
  final digest = SHA256Digest();
  final out = Uint8List(digest.digestSize);
  final input = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  digest.update(input, 0, input.length);
  digest.doFinal(out, 0);
  return out.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
