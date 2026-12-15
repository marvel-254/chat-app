-- ============================================================
-- Apps & Bots (issues #240, #241, #242)
--
-- Adds the backend for in-chat game sessions (turn-based, #241) and
-- watch-party sessions (synced playback, #242), plus the interactive
-- chat card messages that link to them (#241/#242). #240 (HTML5 game
-- hosting + WebView runner) is client/asset work; this migration covers
-- the session tables both games and watch parties share the chat-card
-- pattern with.
--
-- Security notes:
--  * All writes go through SECURITY DEFINER RPCs that verify membership
--    with public.is_conversation_member (SECURITY DEFINER, non-recursive).
--    There are deliberately NO direct insert/update policies on the session
--    tables, so a client cannot write sessions directly.
--  * The two card message formats are plaintext JSON pointers to an
--    RLS-protected session. They are exempted from the Signal-only insert
--    trigger (see below) because the card carries no private message
--    content — only a session id and public media metadata.
-- ============================================================

-- ------------------------------------------------------------
-- 1. Allow the two interactive card formats
-- ------------------------------------------------------------
alter table public.messages
  drop constraint if exists messages_content_format_check;

alter table public.messages
  add constraint messages_content_format_check
  check (content_format in (
    'legacy_unversioned',
    'legacy_plaintext',
    'signal_v1',
    'poll_v1',
    'game_challenge_v1',
    'watch_party_v1'
  ));

-- Replace the Signal-only insert trigger so the two plaintext card formats
-- are accepted while every other message still must be a Signal envelope.
create or replace function public.bro_require_signal_message()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.content_format = 'signal_v1' then
    if left(new.content, 5) is distinct from 'sig2:' then
      raise exception using errcode = '42501',
        message = 'end-to-end encrypted messages are required';
    end if;
  elsif new.content_format in ('game_challenge_v1', 'watch_party_v1') then
    -- Plaintext interactive card: a pointer to an RLS-protected session.
    if btrim(new.content) = '' then
      raise exception 'card content cannot be empty';
    end if;
  else
    raise exception using errcode = '42501',
      message = 'end-to-end encrypted messages are required';
  end if;
  return new;
end;
$$;

-- ------------------------------------------------------------
-- 2. game_sessions (#241 — turn-based 2-player)
-- ------------------------------------------------------------
create table if not exists public.game_sessions (
  id uuid primary key default gen_random_uuid(),
  chat_id uuid not null references public.conversations(id) on delete cascade,
  game_id text not null,
  player1_id uuid not null references auth.users(id) on delete cascade,
  player2_id uuid references auth.users(id) on delete cascade,
  current_turn_user_id uuid references auth.users(id) on delete set null,
  player1_score int not null default 0,
  player2_score int not null default 0,
  status text not null default 'waiting'
    check (status in ('waiting', 'active', 'finished')),
  winner_id uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint game_sessions_two_players check (
    player2_id is null or player2_id <> player1_id
  ),
  constraint game_sessions_turn_valid check (
    current_turn_user_id is null
    or current_turn_user_id in (player1_id, player2_id)
  )
);

create index if not exists game_sessions_chat_idx
  on public.game_sessions (chat_id, created_at desc);
create index if not exists game_sessions_player2_idx
  on public.game_sessions (player2_id) where player2_id is not null;

alter table public.game_sessions enable row level security;

-- Participants can read sessions (needed for Realtime and the cards).
-- Writes go exclusively through the SECURITY DEFINER RPCs below.
create policy "Participants can view game sessions"
  on public.game_sessions
  for select
  to authenticated
  using (public.is_conversation_member(chat_id));

grant select on public.game_sessions to authenticated;

-- ------------------------------------------------------------
-- 3. watch_sessions (#242 — synchronized playback)
-- ------------------------------------------------------------
create table if not exists public.watch_sessions (
  id uuid primary key default gen_random_uuid(),
  chat_id uuid not null references public.conversations(id) on delete cascade,
  media_id text not null,
  title text not null,
  thumbnail_url text,
  host_user_id uuid not null references auth.users(id) on delete cascade,
  playback_position double precision not null default 0,
  is_playing boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists watch_sessions_chat_idx
  on public.watch_sessions (chat_id, created_at desc);

alter table public.watch_sessions enable row level security;

create policy "Participants can view watch sessions"
  on public.watch_sessions
  for select
  to authenticated
  using (public.is_conversation_member(chat_id));

grant select on public.watch_sessions to authenticated;

-- ------------------------------------------------------------
-- 4. RPCs — game sessions
-- ------------------------------------------------------------

-- Create a game as player1 (status waiting) and post the challenge card.
create or replace function public.create_game_session(
  p_chat_id uuid,
  p_game_id text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_session uuid;
  v_message uuid;
begin
  if v_user is null then
    raise exception 'Not authenticated' using errcode = '42501';
  end if;
  if not public.is_conversation_member(p_chat_id) then
    raise exception 'Not a participant of this conversation' using errcode = '42501';
  end if;

  insert into public.game_sessions (chat_id, game_id, player1_id, current_turn_user_id, status)
  values (p_chat_id, p_game_id, v_user, v_user, 'waiting')
  returning id into v_session;

  insert into public.messages (conversation_id, sender_id, content, content_format)
  values (
    p_chat_id,
    v_user,
    jsonb_build_object(
      'type', 'game_challenge',
      'session_id', v_session,
      'game_id', p_game_id
    )::text,
    'game_challenge_v1'
  )
  returning id into v_message;

  return to_jsonb((select * from public.game_sessions where id = v_session));
end;
$$;
revoke all on function public.create_game_session(uuid, text) from public, anon;
grant execute on function public.create_game_session(uuid, text) to authenticated;

-- Join a waiting game as player2 and activate it (challenger moves first).
create or replace function public.join_game_session(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_chat uuid;
  v record;
begin
  if v_user is null then
    raise exception 'Not authenticated' using errcode = '42501';
  end if;

  select chat_id into v_chat from public.game_sessions where id = p_session_id;
  if not found then
    raise exception 'Game session not found' using errcode = 'P0002';
  end if;
  if not public.is_conversation_member(v_chat) then
    raise exception 'Not a participant of this conversation' using errcode = '42501';
  end if;

  update public.game_sessions
     set player2_id = v_user,
         status = 'active',
         current_turn_user_id = player1_id,
         updated_at = now()
   where id = p_session_id
     and player2_id is null
     and status = 'waiting'
  returning * into v;

  if not found then
    select * into v from public.game_sessions where id = p_session_id;
    if v.player2_id = v_user then
      return to_jsonb(v); -- already joined
    end if;
    raise exception 'Game session cannot be joined' using errcode = '42501';
  end if;
  return to_jsonb(v);
end;
$$;
revoke all on function public.join_game_session(uuid) from public, anon;
grant execute on function public.join_game_session(uuid) to authenticated;

-- Submit the current player's score and pass the turn to the opponent.
create or replace function public.submit_game_turn(
  p_session_id uuid,
  p_score int
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v record;
begin
  if v_user is null then
    raise exception 'Not authenticated' using errcode = '42501';
  end if;

  select * into v from public.game_sessions where id = p_session_id;
  if not found then
    raise exception 'Game session not found' using errcode = 'P0002';
  end if;
  if not public.is_conversation_member(v.chat_id) then
    raise exception 'Not a participant of this conversation' using errcode = '42501';
  end if;
  if v.status <> 'active' then
    raise exception 'Game session is not active' using errcode = '42501';
  end if;
  if v.current_turn_user_id is distinct from v_user then
    raise exception 'It is not your turn' using errcode = '42501';
  end if;

  if v.player1_id = v_user then
    update public.game_sessions
       set player1_score = player1_score + p_score,
           current_turn_user_id = v.player2_id,
           updated_at = now()
     where id = p_session_id
     returning * into v;
  else
    update public.game_sessions
       set player2_score = player2_score + p_score,
           current_turn_user_id = v.player1_id,
           updated_at = now()
     where id = p_session_id
     returning * into v;
  end if;
  return to_jsonb(v);
end;
$$;
revoke all on function public.submit_game_turn(uuid, int) from public, anon;
grant execute on function public.submit_game_turn(uuid, int) to authenticated;

-- Finish a game and record the winner (either participant may report game over).
create or replace function public.finish_game_session(
  p_session_id uuid,
  p_winner_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v record;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated' using errcode = '42501';
  end if;

  select * into v from public.game_sessions where id = p_session_id;
  if not found then
    raise exception 'Game session not found' using errcode = 'P0002';
  end if;
  if not public.is_conversation_member(v.chat_id) then
    raise exception 'Not a participant of this conversation' using errcode = '42501';
  end if;
  if p_winner_id is not null
     and p_winner_id not in (v.player1_id, v.player2_id) then
    raise exception 'Invalid winner' using errcode = '22023';
  end if;

  update public.game_sessions
     set status = 'finished',
         winner_id = p_winner_id,
         updated_at = now()
   where id = p_session_id
  returning * into v;
  return to_jsonb(v);
end;
$$;
revoke all on function public.finish_game_session(uuid, uuid) from public, anon;
grant execute on function public.finish_game_session(uuid, uuid) to authenticated;

-- Read a game session (for the card / after joining).
create or replace function public.get_game_session(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v record;
begin
  select * into v from public.game_sessions where id = p_session_id;
  if not found then
    raise exception 'Game session not found' using errcode = 'P0002';
  end if;
  if not public.is_conversation_member(v.chat_id) then
    raise exception 'Not a participant of this conversation' using errcode = '42501';
  end if;
  return to_jsonb(v);
end;
$$;
revoke all on function public.get_game_session(uuid) from public, anon;
grant execute on function public.get_game_session(uuid) to authenticated;

-- ------------------------------------------------------------
-- 5. RPCs — watch sessions (#242)
-- ------------------------------------------------------------

-- Create a watch party as host and post the watch-party card.
create or replace function public.create_watch_session(
  p_chat_id uuid,
  p_media_id text,
  p_title text,
  p_thumbnail text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_session uuid;
  v_message uuid;
begin
  if v_user is null then
    raise exception 'Not authenticated' using errcode = '42501';
  end if;
  if not public.is_conversation_member(p_chat_id) then
    raise exception 'Not a participant of this conversation' using errcode = '42501';
  end if;

  insert into public.watch_sessions (chat_id, media_id, title, thumbnail_url, host_user_id)
  values (p_chat_id, p_media_id, p_title, p_thumbnail, v_user)
  returning id into v_session;

  insert into public.messages (conversation_id, sender_id, content, content_format)
  values (
    p_chat_id,
    v_user,
    jsonb_build_object(
      'type', 'watch_party',
      'session_id', v_session,
      'media_id', p_media_id,
      'title', p_title,
      'thumbnail_url', p_thumbnail
    )::text,
    'watch_party_v1'
  )
  returning id into v_message;

  return to_jsonb((select * from public.watch_sessions where id = v_session));
end;
$$;
revoke all on function public.create_watch_session(uuid, text, text, text) from public, anon;
grant execute on function public.create_watch_session(uuid, text, text, text) to authenticated;

-- Update playback position/playing state (any participant may control; the
-- client keeps peers in sync via Realtime).
create or replace function public.set_watch_playback(
  p_session_id uuid,
  p_position double precision,
  p_is_playing boolean
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_chat uuid;
  v record;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated' using errcode = '42501';
  end if;

  select chat_id into v_chat from public.watch_sessions where id = p_session_id;
  if not found then
    raise exception 'Watch session not found' using errcode = 'P0002';
  end if;
  if not public.is_conversation_member(v_chat) then
    raise exception 'Not a participant of this conversation' using errcode = '42501';
  end if;

  update public.watch_sessions
     set playback_position = p_position,
         is_playing = p_is_playing,
         updated_at = now()
   where id = p_session_id
  returning * into v;
  return to_jsonb(v);
end;
$$;
revoke all on function public.set_watch_playback(uuid, double precision, boolean) from public, anon;
grant execute on function public.set_watch_playback(uuid, double precision, boolean) to authenticated;

-- Read a watch session (for the card / when joining).
create or replace function public.get_watch_session(p_session_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v record;
begin
  select * into v from public.watch_sessions where id = p_session_id;
  if not found then
    raise exception 'Watch session not found' using errcode = 'P0002';
  end if;
  if not public.is_conversation_member(v.chat_id) then
    raise exception 'Not a participant of this conversation' using errcode = '42501';
  end if;
  return to_jsonb(v);
end;
$$;
revoke all on function public.get_watch_session(uuid) from public, anon;
grant execute on function public.get_watch_session(uuid) to authenticated;

-- ------------------------------------------------------------
-- 6. Realtime — sync turns/scores and playback between peers
-- ------------------------------------------------------------
alter publication supabase_realtime add table public.game_sessions;
alter publication supabase_realtime add table public.watch_sessions;