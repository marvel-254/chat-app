-- Widen the status-media bucket to the MIME types the composer/client can
-- actually upload.
--
-- The earlier allow-list only covered image/* plus video/mp4 and audio/webm,
-- which misclassified WebM videos as audio and rejected .mov/.m4v/.mkv and
-- HEIC/HEIF photos. Storage enforces this list on upload, so the client
-- capabilities must match the bucket or valid uploads are rejected.
--
-- NOTE: this deliberately does not narrow anything; it only adds the types the
-- client sends, so it is safe to apply on top of 20261227000000.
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