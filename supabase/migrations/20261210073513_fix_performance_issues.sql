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
-- NOTE: Do NOT use EXISTS that self-references conversation_participants
-- as this causes RLS recursion (42P17 error). Use the SECURITY DEFINER helper
-- from 20261110000000_peer_identity_co_participants.sql instead.
drop policy if exists "Users can view conversation participants" on public.conversation_participants;
create policy "Users can view conversation participants"
  on public.conversation_participants for select
  using (
    user_id = (select auth.uid())
    or public.is_conversation_member(conversation_id)
  );

-- ============================================================
-- 3. Consolidate duplicate permissive policies where possible
-- ============================================================
-- Some tables have multiple policies for the same operation that can be merged

-- Push tokens - consolidate
drop policy if exists "Users can view own push tokens" on public.push_tokens;
drop policy if exists "Users can insert own push tokens" on public.push_tokens;
drop policy if exists "Users can delete own push tokens" on public.push_tokens;

drop policy if exists "Users can manage own push tokens" on public.push_tokens;
create policy "Users can manage own push tokens"
  on public.push_tokens for all
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- Close friends - consolidate (members table keyed by owner_id/friend_id)
drop policy if exists "Users can view own close friends" on public.close_friend_members;
drop policy if exists "Users can insert own close friends" on public.close_friend_members;
drop policy if exists "Users can delete own close friends" on public.close_friend_members;

create policy "Users can manage own close friends"
  on public.close_friend_members for all
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()));

-- Follow relationships
drop policy if exists "Users can view follows" on public.user_follows;
drop policy if exists "Users can insert follows" on public.user_follows;
drop policy if exists "Users can delete follows" on public.user_follows;

create policy "Users can view all follows"
  on public.user_follows for select
  using (true);

drop policy if exists "Users can manage own follows" on public.user_follows;
create policy "Users can insert own follows"
  on public.user_follows for insert
  with check (follower_id = (select auth.uid()));
create policy "Users can delete own follows"
  on public.user_follows for delete
  using (follower_id = (select auth.uid()));

-- ============================================================
