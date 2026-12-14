import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bro_chat/services/avatar_upload.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('recognizes portable photo formats from their byte signatures', () {
    expect(avatarFormat(Uint8List.fromList([0xff, 0xd8, 0xff])),
        AvatarFormat.jpeg);
    expect(
      avatarFormat(
          Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10])),
      AvatarFormat.png,
    );
    expect(
        avatarFormat(Uint8List.fromList('GIF89a'.codeUnits)), AvatarFormat.gif);
    expect(avatarFormat(Uint8List.fromList('RIFF0000WEBP'.codeUnits)),
        AvatarFormat.webp);
  });

  test('rejects empty, unknown, and oversized photos', () {
    expect(() => avatarFormat(Uint8List(0)), throwsArgumentError);
    expect(() => avatarFormat(Uint8List.fromList('not an image'.codeUnits)),
        throwsArgumentError);
    expect(
        () => avatarFormat(Uint8List(maxAvatarBytes + 1)), throwsArgumentError);
  });

  test('a matching signature alone does not pass image validation', () async {
    await expectLater(
      validateAvatarImage(Uint8List.fromList('GIF89a'.codeUnits)),
      throwsArgumentError,
    );
  });

  test('cleanup is limited to managed avatars in the same bucket and folder',
      () {
    const folder =
        'https://img.example/storage/v1/object/public/avatars/alice/';
    expect(managedAvatarPath('${folder}avatar.jpg?v=1', folder, 'alice'),
        'alice/avatar.jpg');
    const file = 'avatar-12345678-1234-1234-1234-123456789abc.webp';
    expect(managedAvatarPath('$folder$file', folder, 'alice'), 'alice/$file');
    expect(managedAvatarPath('${folder}status/a.png', folder, 'alice'), isNull);
    expect(
        managedAvatarPath('${folder}my-status.png', folder, 'alice'), isNull);
    expect(
        managedAvatarPath(
            folder.replaceFirst('alice', 'bob') + file, folder, 'alice'),
        isNull);
    expect(
        managedAvatarPath(
            folder.replaceFirst('img.example', 'outside.example') + file,
            folder,
            'alice'),
        isNull);
  });

  test('squareCropRect centers a non-square source', () {
    final r = squareCropRect(const ui.Size(400, 200));
    expect(r.width, 200);
    expect(r.height, 200);
    expect(r.center, const ui.Offset(200, 100));
  });

  test('squareCropRect honors a supplied centre on a long axis', () {
    // 800x400: the 400px square can slide along the 800px axis.
    final r = squareCropRect(const ui.Size(800, 400),
        side: 400, center: const ui.Offset(200, 200));
    expect(r.center, const ui.Offset(200, 200));
    expect(r.width, 400);
  });

  test('squareCropRect clamps an off-screen centre into bounds', () {
    final r = squareCropRect(const ui.Size(400, 400),
        center: const ui.Offset(5000, 5000));
    expect(r.center, const ui.Offset(200, 200));
  });

  test('optimizeAvatar square-crops to 512 and re-encodes', () async {
    final bytes = await _makeImage(400, 200, Colors.red); // non-square
    final out = await optimizeAvatar(bytes);
    expect(avatarFormat(out), isNot(AvatarFormat.gif));

    final codec = await ui.instantiateImageCodec(out);
    final frame = await codec.getNextFrame();
    expect(frame.image.width, 512);
    expect(frame.image.height, 512);
    frame.image.dispose();
    codec.dispose();
  });

  test('optimizeAvatar rejects undecodable input', () async {
    expect(
      () => optimizeAvatar(Uint8List.fromList(List.filled(64, 0))),
      throwsA(anything),
    );
  });
}

Future<Uint8List> _makeImage(int w, int h, Color color) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    ui.Paint()..color = color,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}
