-- Per-user conversation archive + soft delete ("delete for me"), WhatsApp-style.
--
-- Each participant controls their own view of a conversation:
--   * archive  -> the chat moves into an "Archived" section for that user only
--   * delete   -> the chat disappears from that user's list entirely, while the
--                 other participant keeps it untouched
--
-- The flags live on `conversation_participants` (one row per user per chat), so
-- they never leak across accounts.  `converse_rows` filters out soft-deleted
-- chats and exposes `is_archived` so the client can split the list in two.

-- ---------------------------------------------------------------------------
-- 1. New per-participant columns
-- ---------------------------------------------------------------------------
alter table public.conversation_participants
  add column if not exists is_archived boolean not null default false,
  add column if not exists archived_at timestamptz,
  add column if not exists is_deleted boolean not null default false,
  add column if not exists deleted_at timestamptz;

create index if not exists conversation_participants_archived_idx
  on public.conversation_participants (user_id, is_archived)
  where is_archived = true;

-- ---------------------------------------------------------------------------
-- 2. Drop dependents so the list RPCs can be recreated with the new column
-- ---------------------------------------------------------------------------
drop view if exists public.conversations_with_missed_calls;
drop function if exists public.get_all_conversations_for_user();
drop function if exists public.get_conversations_for_user();

-- ---------------------------------------------------------------------------
-- 3. Recreate converse_rows: hide deleted chats, expose is_archived
-- ---------------------------------------------------------------------------
create or replace view public.converse_rows
with (security_barrier = true, security_invoker = false) as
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
  (select
     case
       when p.photo_visibility = 'everyone' then p.avatar_url
       when p.photo_visibility = 'contacts'
         and public.shares_conversation(auth.uid(), p.id) then p.avatar_url
       else null
     end
   from public.profiles p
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
    order by m.created_at desc limit 1) as last_message_format,
  (select cp.is_archived from public.conversation_participants cp
    where cp.conversation_id = c.id and cp.user_id = auth.uid()
    limit 1) as is_archived
from public.conversations c
where exists (
  select 1 from public.conversation_participants cp
  where cp.conversation_id = c.id
    and cp.user_id = auth.uid()
    and cp.is_deleted = false
);

revoke all on public.converse_rows from public, anon;
grant select on public.converse_rows to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Recreate the list RPCs with is_archived in their contract
-- ---------------------------------------------------------------------------
create function public.get_conversations_for_user()
returns table (
  conversation_id uuid,
  created_at timestamptz,
  updated_at timestamptz,
  peer_id uuid,
  peer_username text,
  peer_display_name text,
  peer_avatar_url text,
  last_message text,
  last_message_at timestamptz,
  unread_count int,
  is_locked boolean,
  is_circle boolean,
  circle_id uuid,
  circle_name text,
  circle_avatar_path text,
  last_message_format text,
  is_group boolean,
  group_id uuid,
  group_name text,
  group_avatar_path text,
  is_archived boolean
)
language sql stable security definer set search_path = ''
as $$
  select c.conversation_id,
         c.created_at,
         c.updated_at,
         case when gc.group_id is null then c.peer_id else null end,
         case when gc.group_id is null then c.peer_username else null end,
         case when gc.group_id is null then c.peer_display_name else null end,
         case when gc.group_id is null then c.peer_avatar_url else null end,
         c.last_message,
         c.last_message_at,
         c.unread_count,
         c.is_locked,
         false as is_circle,
         null::uuid as circle_id,
         null::text as circle_name,
         null::text as circle_avatar_path,
         c.last_message_format,
         gc.group_id is not null as is_group,
         g.id as group_id,
         g.name as group_name,
         g.avatar_path as group_avatar_path,
         c.is_archived
  from public.converse_rows c
  left join public.group_conversations gc on gc.conversation_id = c.conversation_id
  left join public.groups g on g.id = gc.group_id;
$$;
grant execute on function public.get_conversations_for_user() to authenticated;

create function public.get_all_conversations_for_user()
returns table (
  conversation_id uuid,
  created_at timestamptz,
  updated_at timestamptz,
  peer_id uuid,
  peer_username text,
  peer_display_name text,
  peer_avatar_url text,
  last_message text,
  last_message_at timestamptz,
  unread_count int,
  is_locked boolean,
  is_circle boolean,
  circle_id uuid,
  circle_name text,
  circle_avatar_path text,
  last_message_format text,
  is_group boolean,
  group_id uuid,
  group_name text,
  group_avatar_path text,
  is_archived boolean
)
language sql stable security definer set search_path = ''
as $$
  select * from public.get_conversations_for_user();
$$;
grant execute on function public.get_all_conversations_for_user() to authenticated;

-- Preserve the missed-call helper view with the widened list contract.
create view public.conversations_with_missed_calls as
select
  c.*,
  coalesce(mc.missed_count, 0) as missed_call_count
from public.get_conversations_for_user() c
left join lateral (
  select count(*) as missed_count
  from public.call_history ch
  join public.conversation_participants cp on cp.conversation_id = ch.conversation_id
  where ch.conversation_id = c.conversation_id
    and cp.user_id = auth.uid()
    and ch.user_id = auth.uid()
    and ch.direction = 'incoming'
    and ch.status = 'missed'
    and ch.started_at > coalesce((
      select max(m.read_at)
      from public.messages m
      join public.conversation_participants cp2 on cp2.conversation_id = m.conversation_id
      where m.conversation_id = c.conversation_id
        and cp2.user_id = auth.uid()
        and m.sender_id != auth.uid()
    ), '1970-01-01'::timestamptz)
) mc on true;
grant select on public.conversations_with_missed_calls to authenticated;

-- ---------------------------------------------------------------------------
-- 5. New activity revives archived / deleted chats (WhatsApp behavior)
-- ---------------------------------------------------------------------------
create or replace function public.revive_conversation_on_new_message()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  update public.conversation_participants
     set is_deleted = false,
         deleted_at = null,
         is_archived = false,
         archived_at = null
   where conversation_id = new.conversation_id
     and (is_deleted or is_archived);
  return new;
end;
$$;

drop trigger if exists revive_conversation_on_new_message on public.messages;
create trigger revive_conversation_on_new_message
  after insert on public.messages
  for each row execute function public.revive_conversation_on_new_message();

-- ---------------------------------------------------------------------------
-- 6. Mutation RPCs — all scoped to the caller's own participant row
-- ---------------------------------------------------------------------------
create or replace function public.set_conversation_archived(
  p_conversation_id uuid,
  p_archived boolean
)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  my_uid uuid := auth.uid();
begin
  if my_uid is null then
    raise exception 'unauthenticated call';
  end if;

  update public.conversation_participants
     set is_archived = p_archived,
         archived_at = case when p_archived then now() else null end
   where conversation_id = p_conversation_id and user_id = my_uid;

  if not found then
    raise exception 'not a participant';
  end if;
end;
$$;
grant execute on function public.set_conversation_archived(uuid, boolean) to authenticated;

create or replace function public.delete_conversation_for_me(p_conversation_id uuid)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  my_uid uuid := auth.uid();
begin
  if my_uid is null then
    raise exception 'unauthenticated call';
  end if;

  -- Soft delete: only the caller's participant row is flagged. The other
  -- participant (and the messages) are left completely untouched.
  update public.conversation_participants
     set is_deleted = true,
         deleted_at = now(),
         is_archived = false,
         archived_at = null
   where conversation_id = p_conversation_id and user_id = my_uid;

  if not found then
    raise exception 'not a participant';
  end if;
end;
$$;
grant execute on function public.delete_conversation_for_me(uuid) to authenticated;

-- Note: "mark as unread" is intentionally a per-device view override rather
-- than a server RPC. The messages.guard_message_update trigger forbids
-- recipients from clearing read_at, and mutating shared read state in a group
-- would affect other participants. The client stores a local override which
-- clears as soon as the chat is opened, matching WhatsApp's visible behavior.
