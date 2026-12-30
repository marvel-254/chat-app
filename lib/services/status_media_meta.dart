import 'dart:typed_data';

import 'media_format.dart';

/// Normalizes legacy discriminator and MIME-style status media types.
String statusMediaKind(String? mediaType) {
  final normalized =
      (mediaType ?? 'image').split(';').first.trim().toLowerCase();
  if (normalized.isEmpty) return 'image';
  final slash = normalized.indexOf('/');
  return slash > 0 ? normalized.substring(0, slash) : normalized;
}

/// Pure metadata for status media uploads, kept free of platform imports so
/// it can be unit-tested and reused across native and web builds.

/// Builds a storage-safe filename from the recorder's actual audio MIME type.
/// Native recorders produce M4A while browser recorders produce WebM/Opus;
/// using the MIME prevents native bytes from being labelled as WebM.
String statusVoiceNoteFilename(int seconds, String mime) {
  final normalized = mime.split(';').first.trim().toLowerCase();
  final extension = switch (normalized) {
    'audio/m4a' || 'audio/mp4' || 'audio/x-m4a' => 'm4a',
    'audio/ogg' => 'ogg',
    'audio/opus' => 'opus',
    'audio/wav' || 'audio/x-wav' => 'wav',
    'audio/aac' => 'aac',
    _ => 'webm',
  };
  return 'status-$seconds.$extension';
}
///
/// Status media lives in the private `status-media` bucket, whose storage
/// policies must accept every MIME type this helper emits (#169, #245).
class StatusMediaPlan {
  const StatusMediaPlan._({
    required this.extension,
    required this.contentType,
    required this.maxBytes,
    required this.kind,
  });

  /// Storage-safe extension (always starts with a dot).
  final String extension;

  /// MIME type stored with the object.
  final String contentType;

  /// Per-kind upload cap in bytes.
  final int maxBytes;

  /// `image`, `video`, or `audio`.
  final String kind;

  static const int photoMaxBytes = 5 * 1024 * 1024;
  static const int videoMaxBytes = 20 * 1024 * 1024;
  static const int audioMaxBytes = 5 * 1024 * 1024;

  /// Derives the storage plan from a picker-supplied file name.
  ///
  /// Unknown extensions are treated as JPEG photos (the previous behaviour).
  /// WebM is a container rather than a reliable media kind, so callers that
  /// know the kind (the voice-note composer, for example) can pass [kind] to
  /// disambiguate audio from video. Other extensions keep their explicit MIME
  /// mapping.
  static StatusMediaPlan forFilename(String filename, {String? kind}) {
    final extension = _extensionOf(filename);
    if (kind == 'audio' && extension == '.webm') {
      return const StatusMediaPlan._(
        extension: '.webm',
        contentType: 'audio/webm',
        maxBytes: audioMaxBytes,
        kind: 'audio',
      );
    }
    switch (extension) {
      case '.png':
        return const StatusMediaPlan._(
          extension: '.png',
          contentType: 'image/png',
          maxBytes: photoMaxBytes,
          kind: 'image',
        );
      case '.webp':
        return const StatusMediaPlan._(
          extension: '.webp',
          contentType: 'image/webp',
          maxBytes: photoMaxBytes,
          kind: 'image',
        );
      case '.gif':
        return const StatusMediaPlan._(
          extension: '.gif',
          contentType: 'image/gif',
          maxBytes: photoMaxBytes,
          kind: 'image',
        );
      case '.heic':
        return const StatusMediaPlan._(
          extension: '.heic',
          contentType: 'image/heic',
          maxBytes: photoMaxBytes,
          kind: 'image',
        );
      case '.heif':
        return const StatusMediaPlan._(
          extension: '.heif',
          contentType: 'image/heif',
          maxBytes: photoMaxBytes,
          kind: 'image',
        );
      case '.mp4':
        return const StatusMediaPlan._(
          extension: '.mp4',
          contentType: 'video/mp4',
          maxBytes: videoMaxBytes,
          kind: 'video',
        );
      case '.m4v':
        return const StatusMediaPlan._(
          extension: '.m4v',
          contentType: 'video/mp4',
          maxBytes: videoMaxBytes,
          kind: 'video',
        );
      case '.mov':
        return const StatusMediaPlan._(
          extension: '.mov',
          contentType: 'video/quicktime',
          maxBytes: videoMaxBytes,
          kind: 'video',
        );
      case '.mkv':
        return const StatusMediaPlan._(
          extension: '.mkv',
          contentType: 'video/x-matroska',
          maxBytes: videoMaxBytes,
          kind: 'video',
        );
      case '.webm':
        // A WebM is a video container, but voice notes are also WebM audio.
        // Status composer video sends use this default; callers that know the
        // kind can pass kind: 'audio' to select the audio plan instead.
        return const StatusMediaPlan._(
          extension: '.webm',
          contentType: 'video/webm',
          maxBytes: videoMaxBytes,
          kind: 'video',
        );
      case '.m4a':
        return const StatusMediaPlan._(
          extension: '.m4a',
          contentType: 'audio/mp4',
          maxBytes: audioMaxBytes,
          kind: 'audio',
        );
      case '.aac':
        return const StatusMediaPlan._(
          extension: '.aac',
          contentType: 'audio/aac',
          maxBytes: audioMaxBytes,
          kind: 'audio',
        );
      case '.wav':
        return const StatusMediaPlan._(
          extension: '.wav',
          contentType: 'audio/wav',
          maxBytes: audioMaxBytes,
          kind: 'audio',
        );
      case '.ogg':
        return const StatusMediaPlan._(
          extension: '.ogg',
          contentType: 'audio/ogg',
          maxBytes: audioMaxBytes,
          kind: 'audio',
        );
      case '.opus':
        return const StatusMediaPlan._(
          extension: '.opus',
          contentType: 'audio/opus',
          maxBytes: audioMaxBytes,
          kind: 'audio',
        );
      case '.jpg':
      case '.jpeg':
        return const StatusMediaPlan._(
          extension: '.jpg',
          contentType: 'image/jpeg',
          maxBytes: photoMaxBytes,
          kind: 'image',
        );
      default:
        // Unknown extension: keep the legacy JPEG fallback so old clients and
        // stray files still upload, but never mislabel a video/audio name.
        return const StatusMediaPlan._(
          extension: '.jpg',
          contentType: 'image/jpeg',
          maxBytes: photoMaxBytes,
          kind: 'image',
        );
    }
  }

  /// Builds an upload plan from the actual file bytes.
  ///
  /// Picker filenames are deliberately not consulted: a renamed or mislabeled
  /// file must not be stored with the wrong extension or MIME type. [kind] can
  /// disambiguate MP4/WebM audio from video when the composer knows the source.
  static StatusMediaPlan forBytes(Uint8List bytes, {String? kind}) {
    final format = detectMediaFormat(bytes, kind: kind);
    final plan = forMime(format.contentType);
    if (plan.kind != format.kind) {
      throw ArgumentError('The detected media kind is inconsistent.');
    }
    return plan;
  }

  /// Plan for a known MIME type, used by the viewer and composer when the
  /// container is known independently of the file name.
  static StatusMediaPlan forMime(String mime) {
    final normalized = mime.split(';').first.trim().toLowerCase();
    final extension = switch (normalized) {
      'image/jpeg' => '.jpg',
      'image/png' => '.png',
      'image/webp' => '.webp',
      'image/gif' => '.gif',
      'image/heic' => '.heic',
      'image/heif' => '.heif',
      'video/mp4' => '.mp4',
      'video/webm' => '.webm',
      'video/quicktime' => '.mov',
      'video/x-matroska' => '.mkv',
      'audio/webm' => '.webm',
      'audio/mp4' || 'audio/m4a' || 'audio/x-m4a' => '.m4a',
      'audio/aac' => '.aac',
      'audio/wav' || 'audio/x-wav' => '.wav',
      'audio/ogg' => '.ogg',
      'audio/opus' => '.opus',
      _ => null,
    };
    if (extension == null) return forFilename('file.jpg');
    return forFilename(
      'file$extension',
      kind: normalized.startsWith('audio/') ? 'audio' : null,
    );
  }

  static String _extensionOf(String filename) {
    final dot = filename.lastIndexOf('.');
    if (dot <= 0 || dot == filename.length - 1) return '';
    return filename.substring(dot).toLowerCase();
  }
}