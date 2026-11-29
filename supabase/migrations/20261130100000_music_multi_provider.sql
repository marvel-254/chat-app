-- The original catalogue constraint allowed Audius only.
alter table public.music_tracks drop constraint if exists music_tracks_provider_check;
alter table public.music_tracks
  add constraint music_tracks_provider_check
  check (provider in ('audius', 'youtube', 'deezer', 'itunes'));

-- Provider-qualified track identity. A Deezer or Apple Music id may equal an
-- Audius id, so uniqueness must be scoped by provider.
drop index if exists public.idx_music_tracks_external_unique;
create unique index if not exists idx_music_tracks_provider_external_unique
  on public.music_tracks (provider, external_track_id);

-- Full RPC used by the client. The provider is stored with the reference so a
-- library row can refresh its stream URL from the correct catalogue.
create or replace function public.ensure_music_track(
  p_external_id text,
  p_title text,
  p_artist_name text,
  p_artwork_url text,
  p_canonical_url text,
  p_duration_seconds integer,
  p_provider text
) returns uuid
language plpgsql
security definer
volatile
set search_path = ''
as $$
declare
  v_id uuid;
  v_provider text := case
    when btrim(coalesce(p_provider, '')) = '' then 'audius'
    else btrim(p_provider)
  end;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;
  if p_external_id is null or btrim(p_external_id) = '' then
    raise exception 'External track id required';
  end if;

  select id into v_id
  from public.music_tracks
  where provider = v_provider and external_track_id = p_external_id
  limit 1;
  if v_id is not null then
    return v_id;
  end if;

  insert into public.music_tracks (
    external_track_id, title, artist_name, artwork_url,
    canonical_url, duration_seconds, provider, availability_status
  ) values (
    p_external_id, p_title, p_artist_name, p_artwork_url,
    p_canonical_url, p_duration_seconds, v_provider, 'available'
  )
  returning id into v_id;

  return v_id;
end;
$$;

-- Keep the original six-argument signature for installed clients.
create or replace function public.ensure_music_track(
  p_external_id text,
  p_title text,
  p_artist_name text,
  p_artwork_url text default null,
  p_canonical_url text default null,
  p_duration_seconds integer default null
) returns uuid
language sql
security definer
volatile
set search_path = ''
as $$
  select public.ensure_music_track(
    p_external_id, p_title, p_artist_name, p_artwork_url,
    p_canonical_url, p_duration_seconds, 'audius'
  );
$$;

revoke all on function public.ensure_music_track(text, text, text, text, text, integer, text) from public, anon;
revoke all on function public.ensure_music_track(text, text, text, text, text, integer) from public, anon;
grant execute on function public.ensure_music_track(text, text, text, text, text, integer, text) to authenticated;
grant execute on function public.ensure_music_track(text, text, text, text, text, integer) to authenticated;
