import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Portable image formats supported for profile photos on Android and web.
enum AvatarFormat {
  jpeg('jpg', 'image/jpeg'),
  png('png', 'image/png'),
  webp('webp', 'image/webp'),
  gif('gif', 'image/gif');

  const AvatarFormat(this.extension, this.contentType);

  final String extension;
  final String contentType;
}

const maxAvatarBytes = 5 * 1024 * 1024;

/// Longest edge (in px) of the stored avatar. Avatars display as a circle, so
/// a square source is ideal; anything larger is downscaled on upload.
const kAvatarOutputSize = 512;

/// Determine the content type from bytes rather than the picker filename.
AvatarFormat avatarFormat(Uint8List bytes) {
  if (bytes.length > maxAvatarBytes) {
    throw ArgumentError('Profile photos must be 5 MB or smaller.');
  }

  bool matches(int offset, List<int> signature) {
    if (bytes.length < offset + signature.length) return false;
    for (var i = 0; i < signature.length; i++) {
      if (bytes[offset + i] != signature[i]) return false;
    }
    return true;
  }

  if (matches(0, const [0xff, 0xd8, 0xff])) return AvatarFormat.jpeg;
  if (matches(0, const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) {
    return AvatarFormat.png;
  }
  if (matches(0, const [0x52, 0x49, 0x46, 0x46]) &&
      matches(8, const [0x57, 0x45, 0x42, 0x50])) {
    return AvatarFormat.webp;
  }
  if (matches(0, const [0x47, 0x49, 0x46, 0x38, 0x37, 0x61]) ||
      matches(0, const [0x47, 0x49, 0x46, 0x38, 0x39, 0x61])) {
    return AvatarFormat.gif;
  }
  throw ArgumentError('Choose a JPEG, PNG, WebP, or GIF profile photo.');
}

/// Reject corrupt image files before writing to Storage or updating a profile.
Future<AvatarFormat> validateAvatarImage(Uint8List bytes) async {
  final format = avatarFormat(bytes);
  try {
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 1);
    try {
      final frame = await codec.getNextFrame();
      frame.image.dispose();
    } finally {
      codec.dispose();
    }
  } catch (_) {
    throw ArgumentError("That photo couldn't be opened. Try another image.");
  }
  return format;
}

/// Resolve only avatar filenames managed by this app, in the user's own
/// bucket folder. Never remove a status upload, external URL or nested path.
String? managedAvatarPath(String? url, String folderUrl, String userId) {
  if (url == null) return null;
  final avatar = Uri.tryParse(url);
  final folder = Uri.parse(folderUrl);
  final prefix = folder.path.endsWith('/') ? folder.path : '${folder.path}/';
  if (avatar == null ||
      avatar.scheme != folder.scheme ||
      avatar.authority != folder.authority ||
      !avatar.path.startsWith(prefix)) {
    return null;
  }
  final filename = avatar.path.substring(prefix.length);
  if (!RegExp(
          r'^avatar(?:-[0-9a-f-]{36})?\.(?:jpg|jpeg|png|webp|gif|heic|heif)$')
      .hasMatch(filename)) {
    return null;
  }
  return '$userId/$filename';
}

/// The square to crop out of [size]: [side] px (default: the largest square
/// that fits, i.e. the shorter edge) centred on [center] (default: image
/// centre), clamped so the square stays fully inside the source. The crop UI
/// passes a user-chosen [side]/[center]; omitting both gives a plain
/// centre-crop to the largest square.
ui.Rect squareCropRect(ui.Size size, {double? side, ui.Offset? center}) {
  final double maxSide = math.min(size.width, size.height);
  final double s = math.min(side ?? maxSide, maxSide);
  final ui.Offset c = center ?? ui.Offset(size.width / 2, size.height / 2);
  final double minX = s / 2;
  final double maxX = math.max(minX, size.width - s / 2);
  final double minY = s / 2;
  final double maxY = math.max(minY, size.height - s / 2);
  return ui.Rect.fromCenter(
    center: ui.Offset(_clamp(c.dx, minX, maxX), _clamp(c.dy, minY, maxY)),
    width: s,
    height: s,
  );
}

double _clamp(double value, double min, double max) =>
    value < min ? min : (value > max ? max : value);

/// Decodes [bytes], crops to a square ([side]/[center], or the largest centred
/// square by default), resizes to [kAvatarOutputSize] and re-encodes as PNG.
/// Re-encoding strips EXIF/GPS metadata, so the stored upload carries no
/// embedded location or camera data. Throws ArgumentError on undecodable input.
///
/// PNG is used for the encode because `dart:ui` can only losslessly re-encode
/// here; at 512 px the size is still a small fraction of a phone photo and the
/// avatar is displayed at a few dozen pixels. A WebP encode (via the `image`
/// package) can be layered on later if size needs to shrink further.
Future<Uint8List> optimizeAvatar(
  Uint8List bytes, {
  double? side,
  ui.Offset? center,
}) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final ui.Image source = (await codec.getNextFrame()).image;
  try {
    final ui.Size srcSize =
        ui.Size(source.width.toDouble(), source.height.toDouble());
    final ui.Rect rect = squareCropRect(srcSize, side: side, center: center);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawImageRect(
      source,
      rect,
      ui.Rect.fromLTWH(
          0, 0, kAvatarOutputSize.toDouble(), kAvatarOutputSize.toDouble()),
      ui.Paint(),
    );
    final ui.Picture picture = recorder.endRecording();
    final ui.Image square =
        await picture.toImage(kAvatarOutputSize, kAvatarOutputSize);
    try {
      final ByteData? data =
          await square.toByteData(format: ui.ImageByteFormat.png);
      if (data == null || data.lengthInBytes == 0) {
        throw ArgumentError("Couldn't process that photo. Try another image.");
      }
      return data.buffer.asUint8List();
    } finally {
      square.dispose();
    }
  } finally {
    source.dispose();
    codec.dispose();
  }
}

/// Rectangle (in viewport coords) that a [sourceSize] image occupies when
/// contain-fitted and centred in [viewportSize].
ui.Rect fittedImageRect(ui.Size viewportSize, ui.Size sourceSize) {
  final double scale = math.min(viewportSize.width / sourceSize.width,
      viewportSize.height / sourceSize.height);
  final double fittedW = sourceSize.width * scale;
  final double fittedH = sourceSize.height * scale;
  return ui.Rect.fromLTWH((viewportSize.width - fittedW) / 2,
      (viewportSize.height - fittedH) / 2, fittedW, fittedH);
}

/// Maps a crop square given in viewport coordinates ([cropRect]) to a
/// source-space square — [side] in source px and [center] in source px —
/// assuming the image is contain-fitted and centred in [viewportSize].
({double side, ui.Offset center}) cropToSource({
  required ui.Rect cropRect,
  required ui.Size viewportSize,
  required ui.Size sourceSize,
}) {
  final ui.Rect fitted = fittedImageRect(viewportSize, sourceSize);
  final double scale = fitted.width / sourceSize.width;
  final double side = cropRect.width / scale;
  final ui.Offset center = ui.Offset(
    (cropRect.left + cropRect.width / 2 - fitted.left) / scale,
    (cropRect.top + cropRect.height / 2 - fitted.top) / scale,
  );
  return (side: side, center: center);
}
