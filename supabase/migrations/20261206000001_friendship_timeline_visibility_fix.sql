-- #182: Fix friendship-timeline visibility to match shared timeline contract
-- The RPC should return rows from BOTH friends in the conversation, not just the caller.
-- Also adds owner_id to the output so UI knows who added each entry.
-- Adds delete_friendship_date RPC that either friend can call.

-- 1. Fix friendship_timeline_for_peer to return rows from BOTH friends
drop function if exists public.friendship_timeline_for_peer(uuid, int);

create function public.friendship_timeline_for_peer(
  p_peer_id uuid,
  p_limit int default 100
)
returns table (
  id uuid,
  kind text,
  conversation_id uuid,
  created_at timestamptz,
  photo_path text,
  photo_caption text,
  photo_message_id uuid,
  date_title text,
  occurs_on date,
  remind_annually boolean,
  moment_message_id uuid,
  moment_preview text,
  moment_pinned_at timestamptz,
  moment_sender_id uuid,
  owner_id uuid  -- NEW: who added this entry
)
language sql
stable
security definer
set search_path = ''
as $$
  with conv as (
    select c.id
      from public.conversations c
      join public.conversation_participants cp_me
        on cp_me.conversation_id = c.id and cp_me.user_id = auth.uid()
      join public.conversation_participants cp_peer
        on cp_peer.conversation_id = c.id and cp_peer.user_id = p_peer_id
     where (select count(*) from public.conversation_participants cp
             where cp.conversation_id = c.id) = 2
     limit 1
  ), mine as (
    select auth.uid() as viewer, p_peer_id as peer
  ), first_message as (
    select m.id, m.created_at, m.sender_id, m.content
      from public.messages m
     where m.conversation_id = (select id from conv)
     order by m.created_at asc, m.id asc
     limit 1
  )
  -- Important dates (from BOTH friends)
  select
    d.id,
    'date'::text,
    d.conversation_id,
    d.created_at,
    null::text,
    null::text,
    null::uuid,
    d.title,
    d.occurs_on,
    d.remind_annually,
    null::uuid,
    null::text,
    null::timestamptz,
    null::uuid,
    d.owner_id  -- NEW
    from public.friendship_dates d, conv
   where d.conversation_id = conv.id
     and d.owner_id in ((select viewer from mine), (select peer from mine))
  union all
  -- Shared photos (from BOTH friends)
  select
    p.id,
    'photo'::text,
    p.conversation_id,
    p.created_at,
    p.object_path,
    p.caption,
    p.taken_from_message_id,
    null::text,
    null::date,
    null::boolean,
    null::uuid,
    null::text,
    null::timestamptz,
    null::uuid,
    p.owner_id  -- NEW
    from public.friendship_photos p, conv
   where p.conversation_id = conv.id
     and p.owner_id in ((select viewer from mine), (select peer from mine))
  union all
  -- Memorable moments: pinned messages from either friend
  select
    m.id,
    'moment'::text,
    m.conversation_id,
    m.created_at,
    null::text,
    null::text,
    null::uuid,
    null::text,
    null::date,
    null::boolean,
    m.id,
    left(m.content, 200),
    m.pinned_at,
    m.sender_id,
    m.sender_id as owner_id  -- NEW: who sent the pinned message
    from public.messages m, conv
   where m.conversation_id = conv.id
     and m.pinned_at is not null
  union all
  -- First message, so a brand-new friendship already has a story
  select
    fm.id,
    'first_message'::text,
    (select id from conv),
    fm.created_at,
    null::text,
    null::text,
    null::uuid,
    null::text,
    null::date,
    null::boolean,
    fm.id,
    left(fm.content, 200),
    null::timestamptz,
    fm.sender_id,
    fm.sender_id as owner_id  -- NEW: who sent the first message
    from first_message fm
   where exists (select 1 from conv)
  order by created_at desc, id desc
  limit greatest(coalesce(p_limit, 100), 1);
$$;

revoke execute on function public.friendship_timeline_for_peer(uuid, int) from public, anon;
grant execute on function public.friendship_timeline_for_peer(uuid, int) to authenticated;


-- 2. Add delete_friendship_date RPC: either friend can delete a date they or their friend added
create or replace function public.delete_friendship_date(
  p_date_id uuid
)
returns void
language plpgsql
security definer
set search_path = '' as $$
declare
  v_owner uuid;
  v_conversation_id uuid;
  v_other uuid;
begin
  -- Get the date's owner and conversation
  select owner_id, conversation_id
    into v_owner, v_conversation_id
    from public.friendship_dates
    where id = p_date_id;

  if not found then
    raise exception 'Friendship date not found' using errcode = 'P0001';
  end if;

  -- Verify the caller is a participant in this conversation
  if not exists (
    select 1 from public.conversation_participants
    where conversation_id = v_conversation_id and user_id = auth.uid()
  ) then
    raise exception 'Not a participant in this friendship' using errcode = '42501';
  end if;

  -- Delete the date (either friend can delete)
  delete from public.friendship_dates
  where id = p_date_id;
end;
$$;

revoke execute on function public.delete_friendship_date(uuid) from public, anon;
grant execute on function public.delete_friendship_date(uuid) to authenticated;