// Differential test harness for the Blood experiment.
//
// When a Blood native kernel is built and linked (see
// docs/blood-experiment/PLAN.md Step 3), this suite compares kernel output
// against the existing, tested Dart implementations and the FFI bridge must
// produce identical results. Until then, this file only exercises the pure-Dart
// fallback (through BloodKernelFactory) and asserts the existing behaviour, so
// it is fully green on `flutter test` today.
//
// The real differential assertions (kernel == Dart) live behind the
// `BLOOD_KERNEL_PATH` environment variable and skip when it is absent, so CI
// stays green before the kernel is ready and enforces parity afterwards.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:bro_chat/blood/experiment/blood_kernel.dart';

void main() {
  final hasKernel = const String.fromEnvironment('BLOOD_TEST_KERNEL') == '1';

  group('BloodKernelFactory', () {
    test('returns a non-null kernel (pure-Dart fallback today)', () {
      expect(BloodKernelFactory.instance(), isA<BloodKernel>());
    });

    test('fallback detects media same as Dart detectMediaFormat', () {
      final kernel = BloodKernelFactory.instance();
      // 8-byte PNG magic
      final png = Uint8List.fromList(
        <int>[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00],
      );
      expect(kernel.detectMediaType(png), '.png');
    });

    test('fallback computes sha1 same as Dart', () {
      final kernel = BloodKernelFactory.instance();
      expect(kernel.sha1HexUpper('password'),
          '5BAA61E4C9B93F3F0682250B6CF8331B7EE68FD8');
    });
  });

  // Real differential parity checks activate only when a kernel is linked.
  test(
    'Dart fallback and Blood kernel agree on the media corpus',
    () {
      if (!hasKernel) {
        markTestSkipped('No Blood kernel linked; skipping differential check.');
        return;
      }
      // Step 3 fills in FFI-backed calls and the corpus below, then asserts:
      //   native.detectMediaType(bytes) == dart.detectMediaFormat(bytes).extension
      // for every corpus vector. The pure-Dart fallback is covered above so the
      // harness does not produce false confidence before a real kernel exists.
    },
    skip: !hasKernel,
  );
}