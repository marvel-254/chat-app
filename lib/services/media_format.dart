import 'dart:typed_data';

/// A storage-safe description derived from a file's bytes.
class MediaFormat {
  const MediaFormat._({
    required this.extension,
    required this.contentType,
    required this.kind,
  });

  static const jpeg = MediaFormat._(
    extension: '.jpg',
    contentType: 'image/jpeg',
    kind: 'image',
  );
  static const png = MediaFormat._(
    extension: '.png',
    contentType: 'image/png',
    kind: 'image',
  );
  static const webp = MediaFormat._(
    extension: '.webp',
    contentType: 'image/webp',
    kind: 'image',
  );
  static const gif = MediaFormat._(
    extension: '.gif',
    contentType: 'image/gif',
    kind: 'image',
  );
  static const heic = MediaFormat._(
    extension: '.heic',
    contentType: 'image/heic',
    kind: 'image',
  );
  static const heif = MediaFormat._(
    extension: '.heif',
    contentType: 'image/heif',
    kind: 'image',
  );
  static const mp4 = MediaFormat._(
    extension: '.mp4',
    contentType: 'video/mp4',
    kind: 'video',
  );
  static const m4a = MediaFormat._(
    extension: '.m4a',
    contentType: 'audio/mp4',
    kind: 'audio',
  );
  static const webm = MediaFormat._(
    extension: '.webm',
    contentType: 'video/webm',
    kind: 'video',
  );
  static const audioWebm = MediaFormat._(
    extension: '.webm',
    contentType: 'audio/webm',
    kind: 'audio',
  );
  static const matroska = MediaFormat._(
    extension: '.mkv',
    contentType: 'video/x-matroska',
    kind: 'video',
  );
  static const quicktime = MediaFormat._(
    extension: '.mov',
    contentType: 'video/quicktime',
    kind: 'video',
  );
  static const wav = MediaFormat._(
    extension: '.wav',
    contentType: 'audio/wav',
    kind: 'audio',
  );
  static const ogg = MediaFormat._(
    extension: '.ogg',
    contentType: 'audio/ogg',
    kind: 'audio',
  );
  static const opus = MediaFormat._(
    extension: '.opus',
    contentType: 'audio/opus',
    kind: 'audio',
  );
  static const aac = MediaFormat._(
    extension: '.aac',
    contentType: 'audio/aac',
    kind: 'audio',
  );

  /// Extension including the leading dot, suitable for a Storage object key.
  final String extension;

  /// MIME type to store with the object.
  final String contentType;

  /// `image`, `video`, or `audio`.
  final String kind;
}

/// Detects a supported media format from byte signatures, never a filename.
///
/// [kind] is a hint for containers such as MP4 and WebM whose headers do not
/// always identify their tracks. A caller that knows the selected kind can
/// require it; contradictory explicit signatures are still rejected.
MediaFormat detectMediaFormat(Uint8List bytes, {String? kind}) {
  if (kind != null && !const {'image', 'video', 'audio'}.contains(kind)) {
    throw ArgumentError.value(kind, 'kind', 'Unknown media kind.');
  }

  MediaFormat? format;
  if (_matches(bytes, 0, const [0xff, 0xd8, 0xff])) {
    format = MediaFormat.jpeg;
  } else if (_matches(
      bytes, 0, const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) {
    format = MediaFormat.png;
  } else if (_matches(bytes, 0, 'GIF87a'.codeUnits) ||
      _matches(bytes, 0, 'GIF89a'.codeUnits)) {
    format = MediaFormat.gif;
  } else if (_matches(bytes, 0, 'RIFF'.codeUnits) &&
      _matches(bytes, 8, 'WEBP'.codeUnits)) {
    format = MediaFormat.webp;
  } else if (_matches(bytes, 0, 'RIFF'.codeUnits) &&
      _matches(bytes, 8, 'WAVE'.codeUnits)) {
    format = MediaFormat.wav;
  } else if (_matches(bytes, 0, 'OggS'.codeUnits)) {
    format = _ascii(bytes, 0, 4096).toLowerCase().contains('opushead')
        ? MediaFormat.opus
        : MediaFormat.ogg;
  } else if (bytes.length >= 7 &&
      bytes[0] == 0xff &&
      (bytes[1] & 0xf6) == 0xf0) {
    format = MediaFormat.aac;
  } else if (_matches(bytes, 0, const [0x1a, 0x45, 0xdf, 0xa3])) {
    final header = _ascii(bytes, 0, 4096).toLowerCase();
    if (header.contains('matroska')) {
      if (kind == 'audio') {
        throw ArgumentError('Matroska audio is not supported by this bucket.');
      }
      format = MediaFormat.matroska;
    } else if (kind == 'audio') {
      format = MediaFormat.audioWebm;
    } else {
      format = MediaFormat.webm;
    }
  } else if (_matches(bytes, 4, 'ftyp'.codeUnits)) {
    final brand = _ascii(bytes, 8, 12);
    final header = _ascii(bytes, 8, 128).toLowerCase();
    if (brand == 'avif' || brand == 'avis') {
      throw ArgumentError('AVIF photos are not supported by this bucket.');
    }
    if (header.contains('heic') ||
        const {'heic', 'heix', 'hevc', 'hevx'}.contains(brand)) {
      format = MediaFormat.heic;
    } else if (header.contains('heif') ||
        const {'heif', 'mif1', 'msf1'}.contains(brand)) {
      format = MediaFormat.heif;
    } else if (brand == 'qt  ') {
      format = MediaFormat.quicktime;
    } else if (kind == 'audio' || brand == 'M4A ') {
      format = MediaFormat.m4a;
    } else {
      format = MediaFormat.mp4;
    }
  }

  if (format == null) {
    throw ArgumentError(
      'Choose a supported JPEG, PNG, WebP, GIF, HEIC, video, or audio file.',
    );
  }
  if (kind != null && format.kind != kind) {
    throw ArgumentError(
      'The file contents do not match the selected media type.',
    );
  }
  return format;
}

bool _matches(Uint8List bytes, int offset, List<int> signature) {
  if (offset < 0 || bytes.length < offset + signature.length) return false;
  for (var i = 0; i < signature.length; i++) {
    if (bytes[offset + i] != signature[i]) return false;
  }
  return true;
}

String _ascii(Uint8List bytes, int start, int end) {
  final from = start < 0 ? 0 : (start > bytes.length ? bytes.length : start);
  final to = end < from ? from : (end > bytes.length ? bytes.length : end);
  return String.fromCharCodes(bytes.sublist(from, to));
}
