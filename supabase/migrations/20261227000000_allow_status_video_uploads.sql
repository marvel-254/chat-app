-- Allow status videos to use the same upload cap advertised by the composer.
-- WebM is used by voice notes; MP4 is used by status videos.
update storage.buckets
set file_size_limit = 20971520,
    allowed_mime_types = array[
      'image/jpeg', 'image/png', 'image/webp', 'image/gif',
      'image/heic', 'image/heif',
      'video/mp4', 'video/webm', 'video/quicktime', 'video/x-matroska',
      'audio/webm', 'audio/mp4', 'audio/aac', 'audio/wav', 'audio/ogg',
      'audio/opus'
    ]
where id = 'status-media';
