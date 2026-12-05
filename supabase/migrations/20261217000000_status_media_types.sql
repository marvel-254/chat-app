-- Video and voice statuses (#176)
-- Add a media_type discriminator so the viewer can render video/audio
-- instead of assuming every media_path is an image.
alter table public.statuses
  add column if not exists media_type text
  check (media_type in ('image', 'video', 'audio'));

-- Backfill: existing rows with a media_path were images.
update public.statuses
  set media_type = 'image'
  where media_type is null and media_path is not null;

-- New statuses with media must declare its type.
alter table public.statuses
  add constraint statuses_media_type_with_path
  check (media_path is null or media_type is not null);

-- Keep the viewer fast on media type.
create index if not exists statuses_media_type_idx
  on public.statuses (media_type);
