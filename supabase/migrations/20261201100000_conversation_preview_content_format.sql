-- Include the format of the latest message in conversation-list RPC results
-- so clients can render plaintext and historical ciphertext correctly.
create or replace view public.converse_rows as
select
  c.id as conversation_id,
  c.created_at,
  c.updated_at,
  (select p.id from public.profiles p
     join public.conversation_participants cp on cp.user_id = p.id
    where cp.conversation_id = c.id and cp.user_id <> auth.uid()
    limit 1) as peer_id,
  (select p.username from public.profiles p
     join public.conversation_participants cp on cp.user_id = p.id
    where cp.conversation_id = c.id and cp.user_id <> auth.uid()
    limit 1) as peer_username,
  (select p.display_name from public.profiles p
     join public.conversation_participants cp on cp.user_id = p.id
    where cp.conversation_id = c.id and cp.user_id <> auth.uid()
    limit 1) as peer_display_name,
  (select p.avatar_url from public.profiles p
     join public.conversation_participants cp on cp.user_id = p.id
    where cp.conversation_id = c.id and cp.user_id <> auth.uid()
    limit 1) as peer_avatar_url,
  (select m.content from public.messages m
    where m.conversation_id = c.id
    order by m.created_at desc limit 1) as last_message,
  (select m.created_at from public.messages m
    where m.conversation_id = c.id
    order by m.created_at desc limit 1) as last_message_at,
  (select count(*) from public.messages m
    where m.conversation_id = c.id
      and m.sender_id <> auth.uid()
      and m.read_at is null
  ) as unread_count,
  (exists (
    select 1 from public.conversation_locks cl
    where cl.conversation_id = c.id and cl.user_id = auth.uid()
  )) as is_locked,
  (select m.content_format from public.messages m
    where m.conversation_id = c.id
    order by m.created_at desc limit 1) as last_message_format
from public.conversations c
where exists (
  select 1 from public.conversation_participants cp
  where cp.conversation_id = c.id and cp.user_id = auth.uid()
);

drop function if exists public.get_conversations_for_user();
create function public.get_conversations_for_user()
returns table (
  conversation_id uuid,
  created_at timestamp with time zone,
  updated_at timestamp with time zone,
  peer_id uuid,
  peer_username text,
  peer_display_name text,
  peer_avatar_url text,
  last_message text,
  last_message_at timestamp with time zone,
  unread_count int,
  is_locked boolean,
  is_circle boolean,
  circle_id uuid,
  circle_name text,
  circle_avatar_path text,
  last_message_format text
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    c.conversation_id,
    c.created_at,
    c.updated_at,
    c.peer_id,
    c.peer_username,
    c.peer_display_name,
    c.peer_avatar_url,
    c.last_message,
    c.last_message_at,
    c.unread_count,
    c.is_locked,
    false as is_circle,
    null::uuid as circle_id,
    null::text as circle_name,
    null::text as circle_avatar_path,
    c.last_message_format
  from public.converse_rows c
$$;
grant execute on function public.get_conversations_for_user() to authenticated;

drop function if exists public.get_all_conversations_for_user();
create function public.get_all_conversations_for_user()
returns table (
  conversation_id uuid,
  created_at timestamp with time zone,
  updated_at timestamp with time zone,
  peer_id uuid,
  peer_username text,
  peer_display_name text,
  peer_avatar_url text,
  last_message text,
  last_message_at timestamp with time zone,
  unread_count int,
  is_locked boolean,
  is_circle boolean,
  circle_id uuid,
  circle_name text,
  circle_avatar_path text,
  last_message_format text
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    c.conversation_id,
    c.created_at,
    c.updated_at,
    c.peer_id,
    c.peer_username,
    c.peer_display_name,
    c.peer_avatar_url,
    c.last_message,
    c.last_message_at,
    c.unread_count,
    c.is_locked,
    false as is_circle,
    null::uuid as circle_id,
    null::text as circle_name,
    null::text as circle_avatar_path,
    c.last_message_format
  from public.converse_rows c

  union all

  select
    cp.conversation_id,
    cr.created_at,
    cr.updated_at,
    ci.id as peer_id,
    ci.name as peer_username,
    null::text as peer_display_name,
    ci.avatar_path as peer_avatar_url,
    cr.last_message,
    cr.last_message_at,
    cr.unread_count,
    cr.is_locked,
    true as is_circle,
    ci.id as circle_id,
    ci.name as circle_name,
    ci.avatar_path as circle_avatar_path,
    cr.last_message_format
  from public.conversation_participants_extra cp
  join public.circles ci on ci.id = cp.circle_id
  left join public.converse_rows cr on cr.conversation_id = cp.conversation_id
  where exists (
    select 1
    from public.conversation_participants
    where conversation_id = cp.conversation_id
      and user_id = auth.uid()
  );
$$;