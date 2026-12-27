/// Pure metadata for status media uploads, kept free of platform imports so
/// it can be unit-tested and reused across native and web builds.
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

  /// Plan for a known MIME type, used by the viewer and composer when the
  /// container is known independently of the file name.
  static StatusMediaPlan forMime(String mime) {
    switch (mime) {
      case 'video/webm':
        return const StatusMediaPlan._(
          extension: '.webm',
          contentType: 'video/webm',
          maxBytes: videoMaxBytes,
          kind: 'video',
        );
      case 'video/mp4':
        return const StatusMediaPlan._(
          extension: '.mp4',
          contentType: 'video/mp4',
          maxBytes: videoMaxBytes,
          kind: 'video',
        );
      case 'audio/webm':
        return const StatusMediaPlan._(
          extension: '.webm',
          contentType: 'audio/webm',
          maxBytes: audioMaxBytes,
          kind: 'audio',
        );
      default:
        return forFilename('file.jpg');
    }
  }

  static String _extensionOf(String filename) {
    final dot = filename.lastIndexOf('.');
    if (dot <= 0 || dot == filename.length - 1) return '';
    return filename.substring(dot).toLowerCase();
  }
}