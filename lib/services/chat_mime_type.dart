/// Maximum object size accepted by the private `chat-files` bucket.
const maxChatAttachmentBytes = 20 * 1024 * 1024;

bool chatAttachmentTooLarge(int bytes) => bytes > maxChatAttachmentBytes;

/// Pure MIME-type mapping for chat attachments, kept free of platform imports
/// so it can be unit-tested on web and native alike.
///
/// Containers map to their standard types (e.g. `.mov` -> video/quicktime,
/// `.webm` -> video/webm) and voice-note/audio extensions are recognized, so
/// uploads are served and played correctly instead of falling through to
/// application/octet-stream.
String chatMimeType(String filename) {
  final parts = filename.split('.');
  if (parts.length < 2) return 'application/octet-stream';
  final ext = parts.last.toLowerCase();
  return switch (ext) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'gif' => 'image/gif',
    'webp' => 'image/webp',
    'heic' => 'image/heic',
    'heif' => 'image/heif',
    'mp4' || 'm4v' => 'video/mp4',
    'mov' => 'video/quicktime',
    'webm' => 'video/webm',
    'mkv' => 'video/x-matroska',
    'm4a' => 'audio/mp4',
    'aac' => 'audio/aac',
    'wav' => 'audio/wav',
    'ogg' => 'audio/ogg',
    'opus' => 'audio/opus',
    'mp3' => 'audio/mpeg',
    'm4b' => 'audio/mp4',
    'pdf' => 'application/pdf',
    'doc' => 'application/msword',
    'docx' =>
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls' => 'application/vnd.ms-excel',
    'xlsx' =>
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'ppt' => 'application/powerpoint',
    'pptx' =>
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'txt' => 'text/plain',
    'csv' => 'text/csv',
    'json' => 'application/json',
    'zip' => 'application/zip',
    _ => 'application/octet-stream',
  };
}