-- Fix performance issues from Supabase advisor
-- Issue #263: Triage Supabase production database advisor warnings
-- 1. Remove duplicate index idx_music_favorites_user (duplicate of idx_music_favorites_user_id)
-- 2. Wrap auth.uid() calls in scalar subqueries to avoid per-row re-evaluation
-- 3. Consolidate redundant permissive policies where applicable

-- ============================================================
-- 1. Remove duplicate index on music_favorites
-- ============================================================
drop index if exists public.idx_music_favorites_user;

-- ============================================================
-- 2. Wrap auth.uid() calls in scalar subqueries for RLS policies
-- This avoids per-row re-evaluation of auth functions
-- ============================================================

-- messages table policies
drop policy if exists "Users can view own messages" on public.messages;
create policy "Users can view own messages"
  on public.messages for select
  using (sender_id = (select auth.uid()));

drop policy if exists "Users can insert own messages" on public.messages;
create policy "Users can insert own messages"
  on public.messages for insert
  with check (sender_id = (select auth.uid()));

drop policy if exists "Users can update own messages" on public.messages;
create policy "Users can update own messages"
  on public.messages for update
  using (sender_id = (select auth.uid()))
  with check (sender_id = (select auth.uid()));

drop policy if exists "Users can delete own messages" on public.messages;
create policy "Users can delete own messages"
  on public.messages for delete
  using (sender_id = (select auth.uid()));

-- conversation_participants policies
drop policy if exists "Users can view own conversation participants" on public.conversation_participants;
create policy "Users can view own conversation participants"
  on public.conversation_participants for select
  using (user_id = (select auth.uid()));

drop policy if exists "Users can insert own conversation participants" on public.conversation_participants;
create policy "Users can insert own conversation participants"
  on public.conversation_participants for insert
  with check (user_id = (select auth.uid()));

drop policy if exists "Users can delete own conversation participants" on public.conversation_participants;
create policy "Users can delete own conversation participants"
  on public.conversation_participants for delete
  using (user_id = (select auth.uid()));

-- profiles policies
drop policy if exists "Users can view own profile" on public.profiles;
create policy "Users can view own profile"
  on public.profiles for select
  using (id = (select auth.uid()));

drop policy if exists "Users can update own profile" on public.profiles;
create policy "Users can update own profile"
  on public.profiles for update
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

-- music_favorites policies
drop policy if exists "Users can view own favorites" on public.music_favorites;
create policy "Users can view own favorites"
  on public.music_favorites for select
  using (user_id = (select auth.uid()));

drop policy if exists "Users can insert own favorites" on public.music_favorites;
create policy "Users can insert own favorites"
  on public.music_favorites for insert
  with check (user_id = (select auth.uid()));

drop policy if exists "Users can delete own favorites" on public.music_favorites;
create policy "Users can delete own favorites"
  on public.music_favorites for delete
  using (user_id = (select auth.uid()));

-- music_playlists policies
drop policy if exists "Users can view own playlists" on public.music_playlists;
create policy "Users can view own playlists"
  on public.music_playlists for select
  using (user_id = (select auth.uid()));

drop policy if exists "Users can insert own playlists" on public.music_playlists;
create policy "Users can insert own playlists"
  on public.music_playlists for insert
  with check (user_id = (select auth.uid()));

drop policy if exists "Users can update own playlists" on public.music_playlists;
create policy "Users can update own playlists"
  on public.music_playlists for update
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists "Users can delete own playlists" on public.music_playlists;
create policy "Users can delete own playlists"
  on public.music_playlists for delete
  using (user_id = (select auth.uid()));

-- music_playlist_tracks policies
drop policy if exists "Users can view own playlist tracks" on public.music_playlist_tracks;
create policy "Users can view own playlist tracks"
  on public.music_playlist_tracks for select
  using (playlist_id in (
    select id from public.music_playlists
    where user_id = (select auth.uid())
  ));

drop policy if exists "Users can insert own playlist tracks" on public.music_playlist_tracks;
create policy "Users can insert own playlist tracks"
  on public.music_playlist_tracks for insert
  with check (playlist_id in (
    select id from public.music_playlists
    where user_id = (select auth.uid())
  ));

drop policy if exists "Users can delete own playlist tracks" on public.music_playlist_tracks;
create policy "Users can delete own playlist tracks"
  on public.music_playlist_tracks for delete
  using (playlist_id in (
    select id from public.music_playlists
    where user_id = (select auth.uid())
  ));

-- music_history policies
drop policy if exists "Users can view own history" on public.music_history;
create policy "Users can view own history"
  on public.music_history for select
  using (user_id = (select auth.uid()));

drop policy if exists "Users can insert own history" on public.music_history;
create policy "Users can insert own history"
  on public.music_history for insert
  with check (user_id = (select auth.uid()));

drop policy if exists "Users can delete own history" on public.music_history;
create policy "Users can delete own history"
  on public.music_history for delete
  using (user_id = (select auth.uid()));

-- music_events policies
drop policy if exists "Users can view own events" on public.music_events;
create policy "Users can view own events"
  on public.music_events for select
  using (user_id = (select auth.uid()));

drop policy if exists "Users can insert own events" on public.music_events;
create policy "Users can insert own events"
  on public.music_events for insert
  with check (user_id = (select auth.uid()));

drop policy if exists "Users can delete own events" on public.music_events;
create policy "Users can delete own events"
  on public.music_events for delete
  using (user_id = (select auth.uid()));

-- discover_saved_videos policies
drop policy if exists "Users can view own saved videos" on public.discover_saved_videos;
create policy "Users can view own saved videos"
  on public.discover_saved_videos for select
  using (user_id = (select auth.uid()));

drop policy if exists "Users can insert own saved videos" on public.discover_saved_videos;
create policy "Users can insert own saved videos"
  on public.discover_saved_videos for insert
  with check (user_id = (select auth.uid()));

drop policy if exists "Users can delete own saved videos" on public.discover_saved_videos;
create policy "Users can delete own saved videos"
  on public.discover_saved_videos for delete
  using (user_id = (select auth.uid()));

-- discover_interests policies
drop policy if exists "Users can view own interests" on public.discover_interests;
create policy "Users can view own interests"
  on public.discover_interests for select
  using (user_id = (select auth.uid()));

drop policy if exists "Users can insert own interests" on public.discover_interests;
create policy "Users can insert own interests"
  on public.discover_interests for insert
  with check (user_id = (select auth.uid()));

drop policy if exists "Users can delete own interests" on public.discover_interests;
create policy "Users can delete own interests"
  on public.discover_interests for delete
  using (user_id = (select auth.uid()));

-- discover_events policies
drop policy if exists "Users can view own events" on public.discover_events;
create policy "Users can view own events"
  on public.discover_events for select
  using (user_id = (select auth.uid()));

drop policy if exists "Users can insert own events" on public.discover_events;
create policy "Users can insert own events"
  on public.discover_events for insert
  with check (user_id = (select auth.uid()));

drop policy if exists "Users can delete own events" on public.discover_events;
create policy "Users can delete own events"
  on public.discover_events for delete
  using (user_id = (select auth.uid()));

-- statuses policies
drop policy if exists "Users can view own statuses" on public.statuses;
create policy "Users can view own statuses"
  on public.statuses for select
  using (user_id = (select auth.uid()));

drop policy if exists "Users can insert own statuses" on public.statuses;
create policy "Users can insert own statuses"
  on public.statuses for insert
  with check (user_id = (select auth.uid()));

drop policy if exists "Users can delete own statuses" on public.statuses;
create policy "Users can delete own statuses"
  on public.statuses for delete
  using (user_id = (select auth.uid()));

-- status_reactions policies
drop policy if exists "Users can view own status reactions" on public.status_reactions;
create policy "Users can view own status reactions"
  on public.status_reactions for select
  using (user_id = (select auth.uid()));

drop policy if exists "Users can insert own status reactions" on public.status_reactions;
create policy "Users can insert own status reactions"
  on public.status_reactions for insert
  with check (user_id = (select auth.uid()));

drop policy if exists "Users can delete own status reactions" on public.status_reactions;
create policy "Users can delete own status reactions"
  on public.status_reactions for delete
  using (user_id = (select auth.uid()));

-- status_views policies
drop policy if exists "Users can view own status views" on public.status_views;
create policy "Users can view own status views"
  on public.status_views for select
  using (viewer_id = (select auth.uid()));

drop policy if exists "Users can insert own status views" on public.status_views;
create policy "Users can insert own status views"
  on public.status_views for insert
  with check (viewer_id = (select auth.uid()));

-- conversation_participants - consolidated policies
drop policy if exists "Users can view conversation participants" on public.conversation_participants;
create policy "Users can view conversation participants"
  on public.conversation_participants for select
  using (
    user_id = (select auth.uid())
    or exists (
      select 1 from public.conversation_participants cp
      where cp.conversation_id = conversation_participants.conversation_id
        and cp.user_id = (select auth.uid())
    )
  );

-- ============================================================
-- 3. Consolidate duplicate permissive policies where possible
-- ============================================================
-- Some tables have multiple policies for the same operation that can be merged

-- Push tokens - consolidate
drop policy if exists "Users can view own push tokens" on public.push_tokens;
drop policy if exists "Users can insert own push tokens" on public.push_tokens;
drop policy if exists "Users can delete own push tokens" on public.push_tokens;

create policy "Users can manage own push tokens"
  on public.push_tokens for all
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- Signal tables - consolidate where possible
drop policy if exists "Users can view own signal identities" on public.signal_identities;
drop policy if exists "Users can insert own signal identities" on public.signal_identities;
drop policy if exists "Users can update own signal identities" on public.signal_identities;
drop policy if exists "Users can delete own signal identities" on public.signal_identities;

create policy "Users can manage own signal identities"
  on public.signal_identities for all
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists "Users can view own signal prekeys" on public.signal_prekeys;
drop policy if exists "Users can insert own signal prekeys" on public.signal_prekeys;
drop policy if exists "Users can delete own signal prekeys" on public.signal_prekeys;

create policy "Users can manage own signal prekeys"
  on public.signal_prekeys for all
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists "Users can view own signal signed prekeys" on public.signal_signed_prekeys;
drop policy if exists "Users can insert own signal signed prekeys" on public.signal_signed_prekeys;
drop policy if exists "Users can delete own signal signed prekeys" on public.signal_signed_prekeys;

create policy "Users can manage own signal signed prekeys"
  on public.signal_signed_prekeys for all
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists "Users can view own signal sessions" on public.signal_sessions;
drop policy if exists "Users can insert own signal sessions" on public.signal_sessions;
drop policy if exists "Users can delete own signal sessions" on public.signal_sessions;

create policy "Users can manage own signal sessions"
  on public.signal_sessions for all
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists "Users can view own signal sender keys" on public.signal_sender_keys;
drop policy if exists "Users can insert own signal sender keys" on public.signal_sender_keys;
drop policy if exists "Users can delete own signal sender keys" on public.signal_sender_keys;

create policy "Users can manage own signal sender keys"
  on public.signal_sender_keys for all
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- Provider configs
drop policy if exists "Users can view provider configs" on public.provider_configs;
drop policy if exists "Users can insert provider configs" on public.provider_configs;

create policy "Users can view provider configs"
  on public.provider_configs for select
  using (true);

create policy "Authenticated users can manage provider configs"
  on public.provider_configs for insert, update, delete
  using ((select auth.uid()) is not null)
  with check ((select auth.uid()) is not null);

-- Close friends - consolidate
drop policy if exists "Users can view own close friends" on public.close_friends;
drop policy if exists "Users can insert own close friends" on public.close_friends;
drop policy if exists "Users can delete own close friends" on public.close_friends;

create policy "Users can manage own close friends"
  on public.close_friends for all
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- Follow relationships
drop policy if exists "Users can view follows" on public.user_follows;
drop policy if exists "Users can insert follows" on public.user_follows;
drop policy if exists "Users can delete follows" on public.user_follows;

create policy "Users can view all follows"
  on public.user_follows for select
  using (true);

create policy "Users can manage own follows"
  on public.user_follows for insert, delete
  using (follower_id = (select auth.uid()))
  with check (follower_id = (select auth.uid()));

-- ============================================================
-- 4. Rebuild indexes that may have been affected
-- ============================================================
-- Ensure all critical indexes exist after policy changes
create index if not exists idx_messages_sender_id on public.messages(sender_id);
create index if not exists idx_messages_conversation_id on public.messages(conversation_id);
create index if not exists idx_conversation_participants_user_id on public.conversation_participants(user_id);
create index if not exists idx_conversation_participants_conversation_id on public.conversation_participants(conversation_id);
create index if not exists idx_music_favorites_user_id on public.music_favorites(user_id);
create index if not exists idx_music_favorites_track_id on public.music_favorites(track_id);
create index if not exists idx_music_favorites_user_track on public.music_favorites(user_id, track_id);
create index if not exists idx_music_playlists_user_id on public.music_playlists(user_id);
create index if not exists idx_music_playlist_tracks_playlist_id on public.music_playlist_tracks(playlist_id);
create index if not exists idx_music_history_user_id on public.music_history(user_id);
create index if not exists idx_music_events_user_id on public.music_events(user_id);
create index if not exists idx_discover_saved_videos_user_id on public.discover_saved_videos(user_id);
create index if not exists idx_discover_interests_user_id on public.discover_interests(user_id);
create index if not exists idx_discover_events_user_id on public.discover_events(user_id);
create index if not exists idx_push_tokens_user_id on public.push_tokens(user_id);
create index if not exists idx_signal_identities_user_id on public.signal_identities(user_id);
create index if not exists idx_signal_prekeys_user_id on public.signal_prekeys(user_id);
create index if not exists idx_signal_signed_prekeys_user_id on public.signal_signed_prekeys(user_id);
create index if not exists idx_signal_sessions_user_id on public.signal_sessions(user_id);
create index if not exists idx_signal_sender_keys_user_id on public.signal_sender_keys(user_id);
create index if not exists idx_close_friends_user_id on public.close_friends(user_id);
create index if not exists idx_user_follows_follower_id on public.user_follows(follower_id);
create index if not exists idx_user_follows_followed_id on public.user_follows(followed_id);
create index if not exists idx_statuses_user_id on public.statuses(user_id);
create index if not exists idx_status_reactions_user_id on public.status_reactions(user_id);
create index if not exists idx_status_views_viewer_id on public.status_views(viewer_id);
create index if not exists idx_close_friends_user_id on public.close_friends(user_id);
create index if not exists idx_provider_configs_user_id on public.provider_configs(user_id);