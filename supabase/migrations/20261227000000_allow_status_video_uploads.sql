-- Allow status videos to use the same upload cap advertised by the composer.
-- WebM is used by voice notes; MP4 is used by status videos.
update storage.buckets
set file_size_limit = 20971520,
    allowed_mime_types = array[
      'image/jpeg', 'image/png', 'image/webp', 'image/gif',
      'video/mp4', 'audio/webm'
    ]
where id = 'status-media';
