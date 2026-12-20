-- Persist photo framing (zoom + pan) so the composer preview matches the
-- status viewer (#243).
--
-- media_scale is the zoom factor (1.0 = default cover framing). offset_x /
-- offset_y are normalized pan positions in [-1, 1] relative to center; 0,0
-- means centered. Defaults preserve existing rows and the current look.
alter table public.statuses
  add column if not exists media_scale double precision not null default 1.0,
  add column if not exists media_offset_x double precision not null default 0.0,
  add column if not exists media_offset_y double precision not null default 0.0;

-- Clamp scale/offset to the ranges the client writes so legacy or manual rows
-- cannot produce unbounded zoom or off-screen framing.
update public.statuses
set media_scale = least(greatest(media_scale, 1.0), 4.0),
    media_offset_x = least(greatest(media_offset_x, -1.0), 1.0),
    media_offset_y = least(greatest(media_offset_y, -1.0), 1.0);

create index if not exists idx_statuses_media_scale
  on public.statuses (media_scale)
  where media_path is not null;