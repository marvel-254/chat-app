-- Make provider track ids unique so a library row resolves to one local track.
create unique index if not exists idx_music_tracks_external_unique
  on public.music_tracks (external_track_id);

-- Provider metadata is public, but track rows have no owner column. Keep the
-- write path in a SECURITY DEFINER RPC so clients cannot mutate other rows.
create or replace function public.ensure_music_track(
  p_external_id text,
  p_title text,
  p_artist_name text,
  p_artwork_url text default null,
  p_canonical_url text default null,
  p_duration_seconds integer default null
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;
  if p_external_id is null or btrim(p_external_id) = '' then
    raise exception 'External track id required';
  end if;

  select id into v_id
  from public.music_tracks
  where external_track_id = p_external_id
  limit 1;
  if v_id is not null then
    return v_id;
  end if;

  insert into public.music_tracks (
    external_track_id, title, artist_name, artwork_url,
    canonical_url, duration_seconds, provider, availability_status
  ) values (
    p_external_id, p_title, p_artist_name, p_artwork_url,
    p_canonical_url, p_duration_seconds, 'audius', 'available'
  )
  returning id into v_id;

  return v_id;
end;
$$;

revoke all on function public.ensure_music_track(text, text, text, text, text, integer) from public, anon;
grant execute on function public.ensure_music_track(text, text, text, text, text, integer) to authenticated;
