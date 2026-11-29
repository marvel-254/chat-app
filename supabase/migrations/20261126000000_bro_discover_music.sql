-- ============================================================
-- Bro Discover and Bro Music MVP Database Schema
-- ============================================================

-- enable extensions
create extension if not exists "uuid-ossp";
create extension if not exists "pgcrypto";

-- ============================================================
-- Bro Discover: YouTube video discovery data
-- ============================================================

-- discover_saved_videos: User-saved YouTube videos (references, not hosted content)
create table if not exists discover_saved_videos (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users on delete cascade not null,
  provider text not null default 'youtube' check (provider in ('youtube')),
  external_video_id text not null,
  title text not null,
  creator_name text not null,
  thumbnail_url text,
  canonical_url text not null,
  created_at timestamptz default now()
);
create index if not exists idx_discover_saved_videos_user_id on discover_saved_videos(user_id);
create index if not exists idx_discover_saved_videos_provider on discover_saved_videos(provider);
create index if not exists idx_discover_saved_videos_external on discover_saved_videos(external_video_id);

-- discover_interests: User's selected interests for recommendation scoring
create table if not exists discover_interests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users on delete cascade not null,
  topic text not null,
  preference_score numeric default 0.5 check (preference_score >= 0 and preference_score <= 1),
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);
create index if not exists idx_discover_interests_user_id on discover_interests(user_id);
create index if not exists idx_discover_interests_topic on discover_interests(topic);
create unique index if not exists idx_discover_interests_user_topic on discover_interests(user_id, topic);

-- discover_events: User interaction events with discovered content
create table if not exists discover_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users on delete cascade not null,
  provider text not null default 'youtube' check (provider in ('youtube')),
  external_content_id text not null,
  event_type text not null check (
    event_type in ('impression', 'play', 'pause', 'completed', 'skip', 'save', 'share', 'not_interested')
  ),
  watch_duration_seconds integer default 0,
  created_at timestamptz default now()
);
create index if not exists idx_discover_events_user_id on discover_events(user_id);
create index if not exists idx_discover_events_provider on discover_events(provider);
create index if not exists idx_discover_events_event_type on discover_events(event_type);
create index if not exists idx_discover_events_content_id on discover_events(external_content_id);

-- ============================================================
-- Bro Music: Audius music discovery and streaming data
-- ============================================================

-- music_tracks: Audius track catalogue references
create table if not exists music_tracks (
  id uuid primary key default gen_random_uuid(),
  provider text not null default 'audius' check (provider in ('audius')),
  external_track_id text not null,
  title text not null,
  artist_name text not null,
  artwork_url text,
  duration_seconds integer,
  canonical_url text,
  availability_status text default 'available' check (availability_status in ('available', 'unavailable', 'limited')),
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);
create index if not exists idx_music_tracks_external on music_tracks(external_track_id);
create index if not exists idx_music_tracks_artist on music_tracks(artist_name);
create index if not exists idx_music_tracks_availability on music_tracks(availability_status);
create index if not exists idx_music_tracks_provider on music_tracks(provider);

-- music_favorites: User's favorite tracks
create table if not exists music_favorites (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users on delete cascade not null,
  track_id uuid references music_tracks(id) on delete cascade not null,
  created_at timestamptz default now()
);
create index if not exists idx_music_favorites_user_id on music_favorites(user_id);
create index if not exists idx_music_favorites_track_id on music_favorites(track_id);
create unique index if not exists idx_music_favorites_user_track on music_favorites(user_id, track_id);

-- music_playlists: User-created playlists
create table if not exists music_playlists (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users on delete cascade not null,
  name text not null,
  description text,
  artwork_url text,
  visibility text default 'private' check (visibility in ('public', 'private')),
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);
create index if not exists idx_music_playlists_user_id on music_playlists(user_id);
create index if not exists idx_music_playlists_visibility on music_playlists(visibility);
create unique index if not exists idx_music_playlists_user_name on music_playlists(user_id, name);

-- music_playlist_tracks: Playlist track ordering
create table if not exists music_playlist_tracks (
  id uuid primary key default gen_random_uuid(),
  playlist_id uuid references music_playlists(id) on delete cascade not null,
  track_id uuid references music_tracks(id) on delete cascade not null,
  position integer not null default 0,
  added_at timestamptz default now()
);
create index if not exists idx_music_playlist_tracks_playlist on music_playlist_tracks(playlist_id);
create index if not exists idx_music_playlist_tracks_track on music_playlist_tracks(track_id);
create unique index if not exists idx_music_playlist_tracks_position on music_playlist_tracks(playlist_id, position);

-- music_history: User's listening history
create table if not exists music_history (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users on delete cascade not null,
  track_id uuid references music_tracks(id) on delete set null,
  played_at timestamptz default now(),
  listened_seconds integer default 0
);
create index if not exists idx_music_history_user_id on music_history(user_id);
create index if not exists idx_music_history_track_id on music_history(track_id);
create index if not exists idx_music_history_played_at on music_history(played_at desc);

-- music_events: User interaction events with music
create table if not exists music_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users on delete cascade not null,
  track_id uuid references music_tracks(id) on delete cascade not null,
  event_type text not null check (
    event_type in ('impression', 'play', 'pause', 'skip', 'completed', 'favorite', 'unfavorite', 'save', 'share')
  ),
  listened_seconds integer default 0,
  created_at timestamptz default now()
);
create index if not exists idx_music_events_user_id on music_events(user_id);
create index if not exists idx_music_events_track_id on music_events(track_id);
create index if not exists idx_music_events_event_type on music_events(event_type);

-- ============================================================
-- Row Level Security Policies
-- ============================================================

-- Enable RLS on all new tables
alter table discover_saved_videos enable row level security;
alter table discover_interests enable row level security;
alter table discover_events enable row level security;
alter table music_tracks enable row level security;
alter table music_favorites enable row level security;
alter table music_playlists enable row level security;
alter table music_playlist_tracks enable row level security;
alter table music_history enable row level security;
alter table music_events enable row level security;

-- ============================================================
-- discover_saved_videos RLS
-- ============================================================
create policy "Users can view own saved videos" on discover_saved_videos for select
  using (auth.uid() = user_id);

create policy "Users can insert own saved videos" on discover_saved_videos for insert
  with check (auth.uid() = user_id);

create policy "Users can delete own saved videos" on discover_saved_videos for delete
  using (auth.uid() = user_id);

-- ============================================================
-- discover_interests RLS
-- ============================================================
create policy "Users can view own interests" on discover_interests for select
  using (auth.uid() = user_id);

create policy "Users can insert own interests" on discover_interests for insert
  with check (auth.uid() = user_id);

create policy "Users can update own interests" on discover_interests for update
  using (auth.uid() = user_id);

create policy "Users can delete own interests" on discover_interests for delete
  using (auth.uid() = user_id);

-- ============================================================
-- discover_events RLS
-- ============================================================
create policy "Users can view own discover events" on discover_events for select
  using (auth.uid() = user_id);

create policy "Users can insert own discover events" on discover_events for insert
  with check (auth.uid() = user_id);

create policy "Users can delete own discover events" on discover_events for delete
  using (auth.uid() = user_id);

-- ============================================================
-- music_tracks RLS (public read, users own writes)
-- ============================================================
create policy "Anyone can view available tracks" on music_tracks for select
  using (availability_status = 'available');

create policy "Users can view own favorite-related tracks" on music_tracks for select
  using (exists (
    select 1 from music_favorites mf where mf.track_id = music_tracks.id and mf.user_id = auth.uid()
  ));

-- ============================================================
-- music_favorites RLS
-- ============================================================
create policy "Users can view own favorites" on music_favorites for select
  using (auth.uid() = user_id);

create policy "Users can insert own favorites" on music_favorites for insert
  with check (auth.uid() = user_id);

create policy "Users can delete own favorites" on music_favorites for delete
  using (auth.uid() = user_id);

-- ============================================================
-- music_playlists RLS
-- ============================================================
create policy "Users can view own playlists" on music_playlists for select
  using (auth.uid() = user_id);

create policy "Users can insert own playlists" on music_playlists for insert
  with check (auth.uid() = user_id);

create policy "Users can update own playlists" on music_playlists for update
  using (auth.uid() = user_id);

create policy "Users can delete own playlists" on music_playlists for delete
  using (auth.uid() = user_id);

-- ============================================================
-- music_playlist_tracks RLS
-- ============================================================
create policy "Users can view playlist tracks" on music_playlist_tracks for select
  using (exists (
    select 1 from music_playlists mp where mp.id = playlist_id and mp.user_id = auth.uid()
  ));

create policy "Users can manage own playlist tracks" on music_playlist_tracks for all
  using (exists (
    select 1 from music_playlists mp where mp.id = playlist_id and mp.user_id = auth.uid()
  ));

-- ============================================================
-- music_history RLS
-- ============================================================
create policy "Users can view own listening history" on music_history for select
  using (auth.uid() = user_id);

create policy "Users can insert own history" on music_history for insert
  with check (auth.uid() = user_id);

-- ============================================================
-- music_events RLS
-- ============================================================
create policy "Users can view own music events" on music_events for select
  using (auth.uid() = user_id);

create policy "Users can insert own music events" on music_events for insert
  with check (auth.uid() = user_id);

create policy "Users can delete own music events" on music_events for delete
  using (auth.uid() = user_id);

-- ============================================================
-- Indexes for performance
-- ============================================================

-- Discover indexes
create index if not exists idx_discover_saved_videos_user_created on discover_saved_videos(user_id, created_at desc);
create index if not exists idx_discover_interests_user_updated on discover_interests(user_id, updated_at desc);
create index if not exists idx_discover_events_user_created on discover_events(user_id, created_at desc);

-- Music indexes
create index if not exists idx_music_tracks_artist_created on music_tracks(artist_name, created_at desc);
create index if not exists idx_music_favorites_user on music_favorites(user_id);
create index if not exists idx_music_playlists_user_created on music_playlists(user_id, created_at desc);
create index if not exists idx_music_history_user_played on music_history(user_id, played_at desc);
create index if not exists idx_music_events_user_created on music_events(user_id, created_at desc);


-- Explicit grants. RLS policies below still enforce row ownership; these only
-- make the tables reachable by the caller roles (Supabase sets the same
-- defaults on hosted projects, spelled out here for fresh/local databases).
grant select, insert, update, delete on
  discover_saved_videos,
  discover_interests,
  discover_events,
  music_tracks,
  music_favorites,
  music_playlists,
  music_playlist_tracks,
  music_history,
  music_events
to authenticated;

-- Anon also needs SELECT on tables referenced from RLS policy subqueries,
-- even when those policies evaluate to false for anonymous callers.
grant select on
  discover_saved_videos,
  discover_interests,
  discover_events,
  music_tracks,
  music_favorites,
  music_playlists,
  music_playlist_tracks,
  music_history,
  music_events
to anon;
