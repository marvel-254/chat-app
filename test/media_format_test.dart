import 'dart:typed_data';

import 'package:bro_chat/services/media_format.dart';
import 'package:bro_chat/services/status_media_meta.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _iso(String brand) => Uint8List.fromList([
      0, 0, 0, 24,
      ...'ftyp'.codeUnits,
      ...brand.codeUnits,
      0, 0, 0, 0,
    ]);

Uint8List _ebml(String docType) => Uint8List.fromList([
      0x1a, 0x45, 0xdf, 0xa3,
      ...List.filled(4, 0),
      ...docType.codeUnits,
    ]);

void main() {
  group('detectMediaFormat', () {
    test('uses image byte signatures rather than a picker extension', () {
      expect(detectMediaFormat(Uint8List.fromList([0xff, 0xd8, 0xff])).contentType,
          'image/jpeg');
      expect(
        detectMediaFormat(Uint8List.fromList([
          0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10,
        ])).contentType,
        'image/png',
      );
      expect(
        detectMediaFormat(Uint8List.fromList('RIFF0000WEBP'.codeUnits))
            .contentType,
        'image/webp',
      );
      expect(
        detectMediaFormat(Uint8List.fromList('GIF89a'.codeUnits)).contentType,
        'image/gif',
      );
      expect(detectMediaFormat(_iso('heic')).contentType, 'image/heic');
      expect(detectMediaFormat(_iso('mif1')).contentType, 'image/heif');
    });

    test('distinguishes video and audio containers', () {
      expect(detectMediaFormat(_iso('isom')).contentType, 'video/mp4');
      expect(detectMediaFormat(_iso('M4A ')).contentType, 'audio/mp4');
      expect(detectMediaFormat(_iso('isom'), kind: 'audio').extension, '.m4a');
      expect(detectMediaFormat(_iso('qt  ')).contentType, 'video/quicktime');
      expect(detectMediaFormat(_ebml('webm')).contentType, 'video/webm');
      expect(
        detectMediaFormat(_ebml('webm'), kind: 'audio').contentType,
        'audio/webm',
      );
      expect(detectMediaFormat(_ebml('matroska')).contentType,
          'video/x-matroska');
    });

    test('recognizes the supported audio signatures', () {
      expect(
        detectMediaFormat(Uint8List.fromList('RIFF0000WAVE'.codeUnits))
            .contentType,
        'audio/wav',
      );
      expect(
        detectMediaFormat(Uint8List.fromList('OggS00000OpusHead'.codeUnits))
            .contentType,
        'audio/opus',
      );
      expect(
        detectMediaFormat(Uint8List.fromList('OggS000000000000'.codeUnits))
            .contentType,
        'audio/ogg',
      );
      expect(
        detectMediaFormat(Uint8List.fromList([0xff, 0xf1, 0x50, 0x80, 0, 0, 0]))
            .contentType,
        'audio/aac',
      );
    });

    test('rejects unknown bytes and contradictory explicit kinds', () {
      expect(() => detectMediaFormat(Uint8List.fromList('not media'.codeUnits)),
          throwsArgumentError);
      expect(
        () => detectMediaFormat(
          Uint8List.fromList([
            0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10,
          ]),
          kind: 'video',
        ),
        throwsArgumentError,
      );
      expect(() => detectMediaFormat(_iso('avif')), throwsArgumentError);
      expect(
        () => detectMediaFormat(_ebml('matroska'), kind: 'audio'),
        throwsArgumentError,
      );
    });
  });

  test('status upload plans come from bytes, not a misleading filename', () {
    final png = Uint8List.fromList([
      0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10,
    ]);
    final plan = StatusMediaPlan.forBytes(png, kind: 'image');
    expect(plan.contentType, 'image/png');
    expect(plan.extension, '.png');
    expect(plan.kind, 'image');
    expect(plan.maxBytes, StatusMediaPlan.photoMaxBytes);

    // The legacy filename helper remains available to older callers, but the
    // upload path uses forBytes and therefore cannot inherit a wrong .mp4 label.
    expect(StatusMediaPlan.forFilename('renamed.mp4').contentType, 'video/mp4');
    expect(StatusMediaPlan.forBytes(png).contentType, 'image/png');
  });
}
