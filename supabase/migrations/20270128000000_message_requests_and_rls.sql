-- Persistent direct-message requests and conversation authorization hardening.
--
-- Existing two-person conversations predate requests and remain accepted
-- contacts. A newly created DM starts as a pending request. The requester may
-- send the first message; the recipient must accept before replying or calling.
-- Declining only hides the request for the recipient; it never deletes the
-- conversation, membership, or messages.

create table if not exists public.dm_message_requests (
  conversation_id uuid primary key references public.conversations on delete cascade,
  sender_id uuid not null references auth.users on delete cascade,
  recipient_id uuid not null references auth.users on delete cascade,
  status text not null default 'pending' check (status in ('pending','accepted','declined')),
  recipient_hidden boolean not null default false,
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  check (sender_id <> recipient_id)
);
alter table public.dm_message_requests
  add column if not exists recipient_hidden boolean not null default false,
  add column if not exists created_at timestamptz not null default now(),
  add column if not exists responded_at timestamptz;
create index if not exists dm_message_requests_recipient_idx
  on public.dm_message_requests (recipient_id, status, created_at desc);
create index if not exists dm_message_requests_sender_idx
  on public.dm_message_requests (sender_id, status, created_at desc);
alter table public.dm_message_requests enable row level security;
revoke all on public.dm_message_requests from public, anon, authenticated;
grant select on public.dm_message_requests to service_role;

-- Direct DMs are exactly two participants, are not backing group conversations,
-- and are not legacy circle conversations. Keep this helper definer-only: it is
-- used by guards and privacy functions, not exposed as a client API.
create or replace function public.is_direct_message_conversation(p_conversation_id uuid)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select p_conversation_id is not null
    and not exists (
      select 1 from public.group_conversations gc
      where gc.conversation_id = p_conversation_id
    )
    and (select count(*) from public.conversation_participants cp
          where cp.conversation_id = p_conversation_id) = 2
    and not exists (
      select 1 from public.conversation_participants_extra cpe
      where cpe.conversation_id = p_conversation_id and cpe.circle_id is not null
    );
$$;
revoke all on function public.is_direct_message_conversation(uuid) from public, anon, authenticated;
grant execute on function public.is_direct_message_conversation(uuid) to service_role;

-- Current-user-only capability used by realtime policies and call RPCs. It
-- deliberately does not accept an arbitrary user id: callers cannot use it to
-- probe another account's membership or request state. Request and block
-- restrictions apply only to direct DMs; existing group/call behavior is kept.
create or replace function public.can_use_call_conversation(p_conversation_id uuid)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select auth.uid() is not null
    and exists (
      select 1 from public.conversation_participants cp
       where cp.conversation_id = p_conversation_id and cp.user_id = auth.uid()
    )
    and (
      not public.is_direct_message_conversation(p_conversation_id)
      or (
        not exists (
          select 1 from public.dm_message_requests r
           where r.conversation_id = p_conversation_id and r.status <> 'accepted'
        )
        and not exists (
          select 1 from public.conversation_participants cp
          join public.blocked_users b
            on (b.blocker_id = auth.uid() and b.blocked_id = cp.user_id)
            or (b.blocked_id = auth.uid() and b.blocker_id = cp.user_id)
           where cp.conversation_id = p_conversation_id and cp.user_id <> auth.uid()
        )
      )
    );
$$;
revoke all on function public.can_use_call_conversation(uuid) from public, anon;
grant execute on function public.can_use_call_conversation(uuid) to authenticated;

-- A pending or declined DM is not yet a contact relationship for privacy.
-- Accepted and legacy conversations retain the old sharing behavior, as do
-- group conversations. Client callers may inspect only their own side of the
-- relationship; service-role/backend calls have no JWT and remain trusted.
-- This prevents an authenticated user from probing arbitrary account pairs.
create or replace function public.shares_conversation(a uuid, b uuid)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select (auth.uid() is null or a = auth.uid())
     and (
       coalesce(a = b and a is not null, false)
       or exists (
         select 1
           from public.conversation_participants x
           join public.conversation_participants y
             on y.conversation_id = x.conversation_id and y.user_id = b
          where x.user_id = a
            and (
              not public.is_direct_message_conversation(x.conversation_id)
              or not exists (
                select 1 from public.dm_message_requests r
                 where r.conversation_id = x.conversation_id
                   and r.status <> 'accepted'
              )
            )
       )
     );
$$;
revoke all on function public.shares_conversation(uuid, uuid) from public, anon;
grant execute on function public.shares_conversation(uuid, uuid) to authenticated, service_role;

-- Serialize creation of a pair so concurrent devices cannot create duplicate
-- DMs. The UUID return contract is kept for existing clients.
create or replace function public.get_or_create_dm(my_id uuid, other_id uuid)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  conv_id uuid;
  request_status text;
  request_sender uuid;
begin
  if auth.uid() is null then
    raise exception 'unauthenticated call';
  end if;
  if my_id is null or other_id is null or my_id <> auth.uid() then
    raise exception 'caller must be my_id';
  end if;
  if my_id = other_id then
    raise exception 'cannot start a conversation with yourself';
  end if;
  if exists (
    select 1 from public.blocked_users
     where (blocker_id = my_id and blocked_id = other_id)
        or (blocker_id = other_id and blocked_id = my_id)
  ) then
    raise exception 'cannot start a conversation with this user';
  end if;
  if not exists (select 1 from public.profiles where id = my_id)
     or not exists (select 1 from public.profiles where id = other_id) then
    raise exception 'unknown user';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(least(my_id, other_id)::text, 2101));
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(greatest(my_id, other_id)::text, 2101));

  select c.id into conv_id
    from public.conversations c
    join public.conversation_participants cp1 on cp1.conversation_id = c.id
    join public.conversation_participants cp2 on cp2.conversation_id = c.id
   where cp1.user_id = my_id and cp2.user_id = other_id
     and (select count(*) from public.conversation_participants cp
           where cp.conversation_id = c.id) = 2
     and not exists (select 1 from public.group_conversations gc
                      where gc.conversation_id = c.id)
     and not exists (select 1 from public.conversation_participants_extra cpe
                      where cpe.conversation_id = c.id and cpe.circle_id is not null)
   limit 1;

  if conv_id is not null then
    select r.status, r.sender_id into request_status, request_sender
      from public.dm_message_requests r where r.conversation_id = conv_id;
    -- A sender may explicitly retry a declined request. The recipient cannot
    -- reopen it by calling this function; only the original sender can retry.
    if request_status = 'declined' and request_sender = my_id then
      update public.dm_message_requests r
         set status = 'pending', recipient_hidden = false,
             created_at = now(), responded_at = null
       where r.conversation_id = conv_id;
    end if;
    return conv_id;
  end if;

  insert into public.conversations (id, created_at, updated_at)
  values (gen_random_uuid(), now(), now()) returning id into conv_id;
  insert into public.conversation_participants (conversation_id, user_id, joined_at)
  values (conv_id, my_id, now()), (conv_id, other_id, now());
  insert into public.dm_message_requests
    (conversation_id, sender_id, recipient_id, status)
  values (conv_id, my_id, other_id, 'pending');
  return conv_id;
end;
$$;
revoke execute on function public.get_or_create_dm(uuid, uuid) from public, anon;
grant execute on function public.get_or_create_dm(uuid, uuid) to authenticated;

-- Return request state for one conversation without exposing the request table
-- to clients. No row means an accepted legacy DM (or a non-DM conversation).
create or replace function public.get_conversation_request_state(p_conversation_id uuid)
returns table (
  request_status text,
  request_direction text,
  sender_id uuid,
  recipient_id uuid
)
language plpgsql stable security definer set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_status text;
  v_direction text;
  v_sender uuid;
  v_recipient uuid;
begin
  if me is null or not exists (
    select 1 from public.conversation_participants cp
     where cp.conversation_id = p_conversation_id and cp.user_id = me
  ) then
    raise exception using errcode = '42501', message = 'Conversation unavailable';
  end if;
  if not public.is_direct_message_conversation(p_conversation_id) then
    return query select 'accepted'::text, null::text, null::uuid, null::uuid;
    return;
  end if;
  select r.status,
         case when r.sender_id = me then 'outgoing' else 'incoming' end,
         r.sender_id, r.recipient_id
    into v_status, v_direction, v_sender, v_recipient
    from public.dm_message_requests r
   where r.conversation_id = p_conversation_id;
  if not found then
    return query select 'accepted'::text, null::text, null::uuid, null::uuid;
  else
    return query select v_status, v_direction, v_sender, v_recipient;
  end if;
end;
$$;
revoke all on function public.get_conversation_request_state(uuid) from public, anon;
grant execute on function public.get_conversation_request_state(uuid) to authenticated;

create or replace function public.accept_message_request(p_conversation_id uuid)
returns void
language plpgsql volatile security definer set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_request public.dm_message_requests;
begin
  if me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  select * into v_request from public.dm_message_requests r
   where r.conversation_id = p_conversation_id for update;
  if not found or v_request.recipient_id <> me or v_request.status <> 'pending'
     or not public.is_direct_message_conversation(p_conversation_id)
     or not exists (select 1 from public.conversation_participants cp
                     where cp.conversation_id = p_conversation_id and cp.user_id = me) then
    raise exception using errcode = '42501', message = 'Message request unavailable';
  end if;
  if exists (
    select 1 from public.blocked_users b
     where (b.blocker_id = v_request.sender_id and b.blocked_id = me)
        or (b.blocker_id = me and b.blocked_id = v_request.sender_id)
  ) then
    raise exception using errcode = '42501', message = 'Message request unavailable';
  end if;
  update public.dm_message_requests r
     set status = 'accepted', recipient_hidden = false, responded_at = now()
   where r.conversation_id = p_conversation_id;
end;
$$;
revoke all on function public.accept_message_request(uuid) from public, anon;
grant execute on function public.accept_message_request(uuid) to authenticated;

create or replace function public.decline_message_request(p_conversation_id uuid)
returns void
language plpgsql volatile security definer set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_request public.dm_message_requests;
begin
  if me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  select * into v_request from public.dm_message_requests r
   where r.conversation_id = p_conversation_id for update;
  if not found or v_request.recipient_id <> me or v_request.status <> 'pending'
     or not public.is_direct_message_conversation(p_conversation_id)
     or not exists (select 1 from public.conversation_participants cp
                     where cp.conversation_id = p_conversation_id and cp.user_id = me) then
    raise exception using errcode = '42501', message = 'Message request unavailable';
  end if;
  -- Keep both participant rows and all messages. Only the recipient's list view
  -- is hidden; the sender can see the declined state and explicitly retry.
  update public.dm_message_requests r
     set status = 'declined', recipient_hidden = true, responded_at = now()
   where r.conversation_id = p_conversation_id;
end;
$$;
revoke all on function public.decline_message_request(uuid) from public, anon;
grant execute on function public.decline_message_request(uuid) to authenticated;

-- Conversation settings and drafts used to be writable through broad table
-- policies. Keep the features, but make every mutation membership-checked and
-- prevent direct table updates from changing shared conversation state.
create or replace function public.set_conversation_message_expiry(
  p_conversation_id uuid,
  p_message_expiry interval
)
returns void
language plpgsql volatile security definer set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_expiry interval := coalesce(p_message_expiry, interval '0');
begin
  if me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  if not exists (
    select 1 from public.conversation_participants cp
     where cp.conversation_id = p_conversation_id and cp.user_id = me
  ) then
    raise exception using errcode = '42501', message = 'Not a participant';
  end if;
  if public.is_direct_message_conversation(p_conversation_id) and exists (
    select 1 from public.dm_message_requests r
     where r.conversation_id = p_conversation_id
       and (r.status = 'declined'
            or (r.status = 'pending' and r.recipient_id = me))
  ) then
    raise exception using errcode = '42501', message = 'Message request is not accepted';
  end if;
  if v_expiry < interval '0'
     or (v_expiry > interval '0' and
         (v_expiry < interval '1 minute' or v_expiry > interval '365 days')) then
    raise exception 'invalid message expiry' using errcode = '22023';
  end if;
  update public.conversations c
     set message_expiry = v_expiry
   where c.id = p_conversation_id;
  if not found then
    raise exception using errcode = '42501', message = 'Conversation unavailable';
  end if;
end;
$$;
revoke all on function public.set_conversation_message_expiry(uuid, interval)
  from public, anon;
grant execute on function public.set_conversation_message_expiry(uuid, interval)
  to authenticated;

create or replace function public.set_conversation_draft(
  p_conversation_id uuid,
  p_draft text
)
returns void
language plpgsql volatile security definer set search_path = ''
as $$
declare
  me uuid := auth.uid();
begin
  if me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  update public.conversation_participants cp
     set draft = p_draft
   where cp.conversation_id = p_conversation_id and cp.user_id = me;
  if not found then
    raise exception using errcode = '42501', message = 'Not a participant';
  end if;
end;
$$;
revoke all on function public.set_conversation_draft(uuid, text)
  from public, anon;
grant execute on function public.set_conversation_draft(uuid, text)
  to authenticated;

-- Request changes bump the existing conversations realtime row. Clients therefore
-- refresh through the same stream as messages instead of polling requests.
create or replace function public.touch_conversation_on_request_change()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  update public.conversations c set updated_at = now()
   where c.id = new.conversation_id;
  return new;
end;
$$;
revoke all on function public.touch_conversation_on_request_change() from public, anon, authenticated;
drop trigger if exists touch_conversation_on_request_change on public.dm_message_requests;
create trigger touch_conversation_on_request_change
  after insert or update on public.dm_message_requests
  for each row execute function public.touch_conversation_on_request_change();

-- Hide a declined incoming request from the normal conversation view. Other
-- participants and all underlying rows remain intact.
drop view if exists public.conversations_with_missed_calls;
drop function if exists public.get_all_conversations_for_user();
drop function if exists public.get_conversations_for_user();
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
  (select case
     when p.photo_visibility = 'everyone' then p.avatar_url
     when p.photo_visibility = 'contacts'
       and public.shares_conversation(auth.uid(), p.id) then p.avatar_url
     else null end
   from public.profiles p
     join public.conversation_participants cp on cp.user_id = p.id
    where cp.conversation_id = c.id and cp.user_id <> auth.uid()
    limit 1) as peer_avatar_url,
  (select m.content from public.messages m
    where m.conversation_id = c.id
      and (m.expires_at is null or m.expires_at > now())
    order by m.created_at desc limit 1) as last_message,
  (select m.created_at from public.messages m
    where m.conversation_id = c.id
      and (m.expires_at is null or m.expires_at > now())
    order by m.created_at desc limit 1) as last_message_at,
  (select count(*) from public.messages m
    where m.conversation_id = c.id and m.sender_id <> auth.uid()
      and m.read_at is null
      and (m.expires_at is null or m.expires_at > now())) as unread_count,
  (exists (select 1 from public.conversation_locks cl
            where cl.conversation_id = c.id and cl.user_id = auth.uid())) as is_locked,
  (select m.content_format from public.messages m
    where m.conversation_id = c.id
      and (m.expires_at is null or m.expires_at > now())
    order by m.created_at desc limit 1) as last_message_format,
  (select cp.is_archived from public.conversation_participants cp
    where cp.conversation_id = c.id and cp.user_id = auth.uid()
    limit 1) as is_archived
from public.conversations c
where exists (
  select 1 from public.conversation_participants cp
   where cp.conversation_id = c.id and cp.user_id = auth.uid()
     and cp.is_deleted = false
)
and not exists (
  select 1 from public.dm_message_requests r
   where r.conversation_id = c.id and r.status = 'declined'
     and r.recipient_id = auth.uid() and r.recipient_hidden
);
revoke all on public.converse_rows from public, anon, authenticated, service_role;
grant select on public.converse_rows to authenticated, service_role;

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
  is_archived boolean,
  request_status text,
  request_direction text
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
         c.is_archived,
         case when gc.group_id is null
                   and public.is_direct_message_conversation(c.conversation_id)
              then coalesce(r.status, 'accepted') end as request_status,
         case when gc.group_id is null and r.conversation_id is not null
                   and public.is_direct_message_conversation(c.conversation_id)
              then case when r.sender_id = auth.uid() then 'outgoing' else 'incoming' end
         end as request_direction
  from public.converse_rows c
  left join public.group_conversations gc on gc.conversation_id = c.conversation_id
  left join public.groups g on g.id = gc.group_id
  left join public.dm_message_requests r on r.conversation_id = c.conversation_id;
$$;
revoke all on function public.get_conversations_for_user() from public, anon;
grant execute on function public.get_conversations_for_user() to authenticated, service_role;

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
  is_archived boolean,
  request_status text,
  request_direction text
)
language sql stable security definer set search_path = ''
as $$ select * from public.get_conversations_for_user(); $$;
revoke all on function public.get_all_conversations_for_user() from public, anon;
grant execute on function public.get_all_conversations_for_user() to authenticated, service_role;

create view public.conversations_with_missed_calls
with (security_invoker = false) as
select c.conversation_id, c.created_at, c.updated_at, c.peer_id,
       c.peer_username, c.peer_display_name, c.peer_avatar_url,
       c.last_message, c.last_message_at, c.unread_count, c.is_locked,
       c.is_circle, c.circle_id, c.circle_name, c.circle_avatar_path,
       c.last_message_format, c.is_group, c.group_id, c.group_name,
       c.group_avatar_path, c.is_archived,
       coalesce(mc.missed_count, 0) as missed_call_count,
       c.request_status, c.request_direction
from public.get_conversations_for_user() c
left join lateral (
  select count(*) as missed_count
  from public.call_history ch
  join public.conversation_participants cp on cp.conversation_id = ch.conversation_id
  where ch.conversation_id = c.conversation_id and cp.user_id = auth.uid()
    and ch.user_id = auth.uid() and ch.direction = 'incoming' and ch.status = 'missed'
    and ch.started_at > coalesce((
      select max(m.read_at) from public.messages m
      join public.conversation_participants cp2 on cp2.conversation_id = m.conversation_id
      where m.conversation_id = c.conversation_id and cp2.user_id = auth.uid()
        and m.sender_id != auth.uid()
    ), '1970-01-01'::timestamptz)
) mc on true;
revoke all on public.conversations_with_missed_calls
  from public, anon, authenticated, service_role;
grant select on public.conversations_with_missed_calls to authenticated, service_role;

-- Message insertion is authorized in both RLS and the trigger. The trigger is
-- defense in depth for scheduled dispatch and for any future policy changes.
create or replace function public.guard_message_insert()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  internal boolean := coalesce(current_setting('bro.scheduled_dispatch', true), '') = 'on';
begin
  if not internal and (auth.uid() is null or new.sender_id is distinct from auth.uid()) then
    raise exception 'sender must be the current user';
  end if;
  if not exists (
    select 1 from public.conversation_participants cp
     where cp.conversation_id = new.conversation_id and cp.user_id = new.sender_id
  ) then
    raise exception 'not a conversation participant';
  end if;
  if btrim(new.content) = '' then
    raise exception 'message cannot be empty';
  end if;
  if char_length(new.content) > 1000000 then
    raise exception 'encrypted message envelope too large';
  end if;

  if public.is_direct_message_conversation(new.conversation_id) then
    if exists (
      select 1 from public.dm_message_requests r
       where r.conversation_id = new.conversation_id
         and (r.status = 'declined'
              or (r.status = 'pending' and r.recipient_id = new.sender_id))
    ) then
      raise exception 'message request is not accepted';
    end if;
    -- Blocks are a direct-DM rule. A block between two users must not silence
    -- unrelated members of a group conversation.
    if exists (
      select 1 from public.conversation_participants cp
      join public.blocked_users b
        on (b.blocker_id = new.sender_id and b.blocked_id = cp.user_id)
        or (b.blocked_id = new.sender_id and b.blocker_id = cp.user_id)
      where cp.conversation_id = new.conversation_id and cp.user_id <> new.sender_id
    ) then
      raise exception 'cannot message this user';
    end if;
  end if;

  if new.reply_to_id is not null and not exists (
    select 1 from public.messages m
     where m.id = new.reply_to_id and m.conversation_id = new.conversation_id
  ) then
    raise exception 'reply must be in the same conversation';
  end if;
  if not internal then
    perform public.check_message_rate(new.sender_id);
  end if;
  return new;
end;
$$;
drop trigger if exists guard_message_insert on public.messages;
create trigger guard_message_insert
  before insert on public.messages
  for each row execute function public.guard_message_insert();

-- Direct table updates are limited to the fields each role actually needs.
-- Security-definer maintenance (expiry propagation, read receipts, pins) runs
-- as the schema owner and is still protected by the immutable identity checks.
create or replace function public.guard_message_update()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  my_uid uuid := auth.uid();
  is_participant boolean;
begin
  if new.id is distinct from old.id
     or new.conversation_id is distinct from old.conversation_id
     or new.sender_id is distinct from old.sender_id
     or new.created_at is distinct from old.created_at then
    raise exception 'message identity fields cannot be changed';
  end if;

  -- Definer maintenance functions (read receipts, pins, and expiry propagation)
  -- run as postgres while retaining the caller JWT. Permit only their actual
  -- maintenance columns; do not give a weaker future definer RPC blanket write
  -- access. Service-role/cron callers have no JWT and remain trusted. Anon can
  -- never use this branch to bypass RLS or the message guard.
  if current_user = 'anon' then
    raise exception 'unauthenticated call';
  end if;
  if current_user <> 'authenticated' then
    if my_uid is not null and
       (to_jsonb(new) - 'pinned_at' - 'read_at' - 'expires_at' - 'content_tsv')
       is distinct from
       (to_jsonb(old) - 'pinned_at' - 'read_at' - 'expires_at' - 'content_tsv') then
      raise exception 'unauthorized message maintenance update';
    end if;
    return new;
  end if;

  if my_uid is null then
    raise exception 'unauthenticated call';
  end if;
  is_participant := exists (
    select 1 from public.conversation_participants cp
    where cp.conversation_id = old.conversation_id and cp.user_id = my_uid
  );
  if not is_participant then
    raise exception 'only conversation participants may update this message';
  end if;

  if my_uid = old.sender_id then
    if new.content is distinct from old.content then
      if old.created_at < now() - interval '15 minutes' then
        raise exception 'message edit window has expired';
      end if;
      new.original_content := coalesce(old.original_content, old.content);
      new.edited_at := now();
    elsif new.content_format is distinct from old.content_format
          or new.original_content is distinct from old.original_content
          or new.edited_at is distinct from old.edited_at then
      -- These fields are maintained by the edit trigger, not by clients.
      raise exception 'senders may only edit message content';
    end if;
    if (to_jsonb(new) - 'content' - 'content_format' - 'original_content'
        - 'edited_at' - 'content_tsv')
       is distinct from
       (to_jsonb(old) - 'content' - 'content_format' - 'original_content'
        - 'edited_at' - 'content_tsv') then
      raise exception 'senders may only edit message content';
    end if;
  else
    if new.read_at is not distinct from old.read_at or new.read_at is null then
      raise exception 'recipients may only set read_at';
    end if;
    if (to_jsonb(new) - 'read_at' - 'content_tsv')
       is distinct from (to_jsonb(old) - 'read_at' - 'content_tsv') then
      raise exception 'recipients may only set read_at';
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists guard_message_update on public.messages;
create trigger guard_message_update
  before update on public.messages
  for each row execute function public.guard_message_update();

-- Close permissive sender-only policies and make expiry a property of every
-- remaining message SELECT path. Membership helpers avoid RLS recursion.
drop policy if exists "conversations for user with privacy" on public.conversation_participants;
drop policy if exists "Users can join conversations" on public.conversation_participants;
drop policy if exists "Users can insert own conversation participants" on public.conversation_participants;
drop policy if exists "Users can delete own conversation participants" on public.conversation_participants;
drop policy if exists "Users leave conversations" on public.conversation_participants;
drop policy if exists "Members see co-participants" on public.conversation_participants;
drop policy if exists "Users can view conversation participants" on public.conversation_participants;
drop policy if exists "Users can view own conversation participants" on public.conversation_participants;
drop policy if exists "Users see own participations" on public.conversation_participants;
drop policy if exists "Participants update own last_read_at" on public.conversation_participants;
drop policy if exists "Participants view conversation members" on public.conversation_participants;

-- Members can read their conversation's participant rows, including co-
-- participants. All participant mutations go through membership-checked RPCs;
-- there is intentionally no direct INSERT, UPDATE, or DELETE policy.
drop policy if exists "Participants update conversation settings" on public.conversations;
create policy "Participants view conversation members"
  on public.conversation_participants for select to authenticated
  using (public.is_conversation_member(conversation_id));

drop policy if exists "Users can view own messages" on public.messages;
drop policy if exists "Participants read messages" on public.messages;
drop policy if exists "Participants read non-expired messages" on public.messages;
create policy "Participants read non-expired messages"
  on public.messages for select to authenticated
  using (public.is_conversation_member(conversation_id)
         and (expires_at is null or expires_at > now()));

drop policy if exists "Users can insert own messages" on public.messages;
drop policy if exists "Members insert message" on public.messages;
create policy "Members insert message"
  on public.messages for insert to authenticated
  with check (sender_id = (select auth.uid()) and public.is_conversation_member(conversation_id));

drop policy if exists "Recipients mark messages read" on public.messages;
drop policy if exists "Users can update own messages" on public.messages;
drop policy if exists "Sender updates own message" on public.messages;
create policy "Sender updates own message"
  on public.messages for update to authenticated
  using (sender_id = (select auth.uid()) and public.is_conversation_member(conversation_id))
  with check (sender_id = (select auth.uid()) and public.is_conversation_member(conversation_id));

-- Recipients still need the legacy read-receipt write path. The update trigger
-- below restricts this policy to changing read_at; the policy alone must not
-- become a way to rewrite message content or moderation fields.
create policy "Recipients mark messages read"
  on public.messages for update to authenticated
  using (sender_id <> (select auth.uid()) and public.is_conversation_member(conversation_id))
  with check (sender_id <> (select auth.uid()) and read_at is not null
              and public.is_conversation_member(conversation_id));

drop policy if exists "Users can delete own messages" on public.messages;
drop policy if exists "Sender deletes own message" on public.messages;
create policy "Sender deletes own message"
  on public.messages for delete to authenticated
  using (sender_id = (select auth.uid()) and public.is_conversation_member(conversation_id));

-- Calls cannot be started or accepted while a DM request is unresolved. The
-- trigger also covers a pre-existing ringing row after migration.
create or replace function public.guard_call_session_request()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if public.is_direct_message_conversation(new.conversation_id)
     and exists (select 1 from public.dm_message_requests r
                  where r.conversation_id = new.conversation_id and r.status <> 'accepted')
     and (tg_op = 'INSERT' or new.status in ('ringing','accepted','connected')) then
    raise exception using errcode = '42501', message = 'Call unavailable';
  end if;
  return new;
end;
$$;
revoke all on function public.guard_call_session_request() from public, anon, authenticated;
drop trigger if exists guard_call_session_request on public.call_sessions;
create trigger guard_call_session_request
  before insert or update on public.call_sessions
  for each row execute function public.guard_call_session_request();

create or replace function public.start_bro_call(p_id uuid, p_conversation uuid, p_peer uuid, p_video boolean)
returns public.call_sessions language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  result public.call_sessions;
  initial_status text := 'ringing';
begin
  if me is null or p_peer is null or me = p_peer
    or exists (select 1 from public.conversation_participants_extra where conversation_id = p_conversation and circle_id is not null)
    or (select count(*) from public.conversation_participants where conversation_id = p_conversation) <> 2
    or (select count(*) from public.conversation_participants where conversation_id = p_conversation
          and user_id in (me, p_peer)) <> 2
    or exists (select 1 from public.dm_message_requests r
               where r.conversation_id = p_conversation and r.status <> 'accepted')
    or exists (select 1 from public.blocked_users where (blocker_id, blocked_id) in ((me,p_peer),(p_peer,me))) then
    raise exception using errcode = '42501', message = 'Call unavailable';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(least(me,p_peer)::text, 1101));
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(greatest(me,p_peer)::text, 1101));
  select * into result from public.call_sessions where id = p_id;
  if found then
    if (result.caller_id, result.callee_id, result.conversation_id, result.video)
        is distinct from (me, p_peer, p_conversation, p_video) then
      raise exception using errcode = '42501', message = 'Call unavailable';
    end if;
    return result;
  end if;
  if (select count(*) from public.call_sessions where caller_id = me
      and started_at > now() - interval '1 minute') >= 8 then
    raise exception 'Too many call attempts';
  end if;
  if exists (select 1 from public.call_sessions where me in (caller_id,callee_id)
      and ended_at is null and expires_at > now()) then
    raise exception 'Already in a call';
  end if;
  if exists (select 1 from public.call_sessions where p_peer in (caller_id,callee_id)
      and ended_at is null and expires_at > now()) then
    initial_status := 'busy';
  end if;
  insert into public.call_sessions(id, conversation_id, caller_id, callee_id, video, status, ended_at)
    values(p_id, p_conversation, me, p_peer, p_video, initial_status,
      case when initial_status = 'busy' then now() end) returning * into result;
  return result;
end $$;
revoke all on function public.start_bro_call(uuid,uuid,uuid,boolean) from public, anon;
grant execute on function public.start_bro_call(uuid,uuid,uuid,boolean) to authenticated;

create or replace function public.advance_bro_call(p_id uuid, p_action text)
returns public.call_sessions language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  result public.call_sessions;
  next_status text;
  instant timestamptz;
begin
  select * into result from public.call_sessions where id = p_id for update;
  if not found or me is null or me not in (result.caller_id,result.callee_id)
     or not exists (select 1 from public.conversation_participants cp
                    where cp.conversation_id = result.conversation_id and cp.user_id = me) then
    raise exception using errcode = '42501', message = 'Call unavailable';
  end if;
  if result.ended_at is not null then return result; end if;
  -- A pre-existing ringing row may be rejected/cancelled during rollout, but
  -- it cannot be accepted or used for media while its DM request is unresolved.
  if p_action in ('accept','connected','heartbeat')
     and not public.can_use_call_conversation(result.conversation_id) then
    raise exception using errcode = '42501', message = 'Call unavailable';
  end if;
  instant := clock_timestamp();
  if result.expires_at <= instant then
    next_status := case when result.status = 'ringing' then 'missed' else 'failed' end;
    instant := result.expires_at;
  elsif p_action = 'accept' then
    if me <> result.callee_id or result.status <> 'ringing' then
      raise exception 'Call is no longer ringing';
    end if;
    if exists (select 1 from public.blocked_users b where (b.blocker_id,b.blocked_id)
        in ((result.caller_id,result.callee_id),(result.callee_id,result.caller_id))) then
      next_status := 'failed';
    else
      next_status := 'accepted';
    end if;
  elsif p_action = 'reject' and me = result.callee_id and result.status = 'ringing' then
    next_status := 'rejected';
  elsif p_action = 'connected' and result.status in ('accepted','connected') then
    next_status := 'connected';
  elsif p_action = 'heartbeat' and result.status = 'connected' then
    next_status := 'connected';
  elsif p_action = 'end' and result.status = 'ringing' and me = result.caller_id then
    next_status := 'cancelled';
  elsif p_action = 'end' and result.status in ('accepted','connected') then
    next_status := case when result.status = 'connected' then 'completed' else 'cancelled' end;
  elsif p_action = 'fail' and (result.status <> 'ringing' or me = result.caller_id) then
    next_status := 'failed';
  elsif p_action = 'refresh' then
    return result;
  else
    raise exception using errcode = '42501', message = 'Invalid call transition';
  end if;
  update public.call_sessions set status = next_status,
    connected_at = case when next_status = 'connected' then coalesce(connected_at, instant) else connected_at end,
    ended_at = case when next_status not in ('accepted','connected') then instant end,
    expires_at = case when next_status in ('accepted','connected') then instant + interval '60 seconds' else expires_at end
    where id = p_id returning * into result;
  return result;
end $$;
revoke all on function public.advance_bro_call(uuid,text) from public, anon;
grant execute on function public.advance_bro_call(uuid,text) to authenticated;

create or replace function public.signal_bro_call(p_id uuid, p_kind text, p_data jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  session public.call_sessions;
begin
  select * into session from public.call_sessions where id = p_id;
  if not found or me is null or me not in (session.caller_id,session.callee_id)
     or not public.can_use_call_conversation(session.conversation_id)
     or exists (select 1 from public.blocked_users b where (b.blocker_id,b.blocked_id)
        in ((session.caller_id,session.callee_id),(session.callee_id,session.caller_id)))
     or session.status not in ('accepted','connected') or session.expires_at <= now()
     or p_kind is null or p_kind not in ('offer','answer','ice','restart','ready')
     or (p_kind in ('offer','answer','restart','ready') and me <> (case when p_kind = 'offer' then session.caller_id else session.callee_id end))
     or jsonb_typeof(p_data) is distinct from 'object' or pg_column_size(p_data) > 65536 then
    raise exception using errcode = '42501', message = 'Signal unavailable';
  end if;
  perform realtime.send(jsonb_build_object('from',me,
    'to',case when me = session.caller_id then session.callee_id else session.caller_id end,
    'kind',p_kind,'data',p_data), 'signal', 'bro-call:' || p_id::text, true);
end $$;
revoke all on function public.signal_bro_call(uuid,text,jsonb) from public, anon;
grant execute on function public.signal_bro_call(uuid,text,jsonb) to authenticated;

-- Legacy WebRTC topics use the same accepted-DM capability as the RPCs. The
-- DO block keeps this migration loadable in minimal fixtures without Realtime.
do $realtime$
begin
  if to_regclass('realtime.messages') is not null then
    drop policy if exists "Conversation members send call signals" on realtime.messages;
    create policy "Conversation members send call signals" on realtime.messages
      for insert to authenticated with check (
        realtime.topic() like 'call:%'
        and exists (
          select 1 from public.conversation_participants cp
          where cp.conversation_id::text = split_part(realtime.topic(), ':', 2)
            and cp.user_id = auth.uid()
            and public.can_use_call_conversation(cp.conversation_id)
        )
      );
    drop policy if exists "Conversation members receive call signals" on realtime.messages;
    create policy "Conversation members receive call signals" on realtime.messages
      for select to authenticated using (
        realtime.topic() like 'call:%'
        and exists (
          select 1 from public.conversation_participants cp
          where cp.conversation_id::text = split_part(realtime.topic(), ':', 2)
            and cp.user_id = auth.uid()
            and public.can_use_call_conversation(cp.conversation_id)
        )
      );
    drop policy if exists call_session_receives_signal on realtime.messages;
    create policy call_session_receives_signal on realtime.messages
      for select to authenticated using (
        exists (
          select 1 from public.call_sessions c
          where realtime.topic() = 'bro-call:' || c.id::text
            and (select auth.uid()) in (c.caller_id, c.callee_id)
            and public.can_use_call_conversation(c.conversation_id)
        )
      );
  end if;
end
$realtime$;

-- Forwarding inserts a new message and therefore must not bypass the request
-- gate in either the source or target conversation.
drop function if exists public.forward_message(uuid, uuid, uuid);
create or replace function public.forward_message(
  p_message_id uuid,
  p_target_conversation_id uuid
)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_sender uuid := auth.uid();
  v_source public.messages%rowtype;
  v_new_message_id uuid;
  v_forward_expiry timestamptz;
begin
  if v_sender is null then
    raise exception 'Not authenticated' using errcode = '42501';
  end if;
  select m.* into v_source
    from public.messages m
    join public.conversation_participants cp
      on cp.conversation_id = m.conversation_id and cp.user_id = v_sender
   where m.id = p_message_id limit 1;
  if not found then
    raise exception 'Source message not found or user not a participant'
      using errcode = 'P0002';
  end if;
  if not exists (
    select 1 from public.conversation_participants
     where conversation_id = p_target_conversation_id and user_id = v_sender
  ) then
    raise exception 'User is not a participant of the target conversation'
      using errcode = '42501';
  end if;
  if v_source.conversation_id = p_target_conversation_id then
    raise exception 'Cannot forward to the same conversation' using errcode = '22023';
  end if;
  if public.is_direct_message_conversation(v_source.conversation_id) and exists (
    select 1 from public.dm_message_requests r
     where r.conversation_id = v_source.conversation_id
       and (r.status = 'declined'
            or (r.status = 'pending' and r.recipient_id = v_sender))
  ) then
    raise exception 'message request is not accepted' using errcode = '42501';
  end if;
  if public.is_direct_message_conversation(p_target_conversation_id) then
    if exists (
      select 1 from public.dm_message_requests r
       where r.conversation_id = p_target_conversation_id
         and (r.status = 'declined'
              or (r.status = 'pending' and r.recipient_id = v_sender))
    ) then
      raise exception 'message request is not accepted' using errcode = '42501';
    end if;
    if exists (
      select 1 from public.conversation_participants cp
      join public.blocked_users b
        on (b.blocker_id = v_sender and b.blocked_id = cp.user_id)
        or (b.blocked_id = v_sender and b.blocker_id = cp.user_id)
       where cp.conversation_id = p_target_conversation_id and cp.user_id <> v_sender
    ) then
      raise exception 'Cannot forward to this conversation' using errcode = '42501';
    end if;
  end if;
  if btrim(coalesce(v_source.content, '')) = ''
     or char_length(coalesce(v_source.content, '')) > 1000000 then
    raise exception 'Source message is not valid for forwarding' using errcode = '22023';
  end if;
  if v_source.expires_at is not null then
    v_forward_expiry := now() + greatest(
      v_source.expires_at - v_source.created_at, interval '1 minute'
    );
  end if;
  insert into public.messages (
    conversation_id, sender_id, content, content_format, reply_to_id,
    forward_from_id, expires_at, created_at
  ) values (
    p_target_conversation_id, v_sender, v_source.content,
    coalesce(v_source.content_format, 'legacy_unversioned'), null,
    coalesce(v_source.forward_from_id, p_message_id), v_forward_expiry, now()
  ) returning id into v_new_message_id;
  return v_new_message_id;
end;
$$;
revoke all on function public.forward_message(uuid, uuid) from public, anon;
grant execute on function public.forward_message(uuid, uuid) to authenticated;

-- Scheduled messages have their own queue and dispatcher. Apply the same DM
-- request and direct-block rules at enqueue time. Their stored payload is
-- plaintext (the dispatcher writes legacy_plaintext), so retain the established
-- 4,000-character scheduled-message limit rather than the message-envelope cap.
create or replace function public.validate_scheduled_message()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_sender uuid := auth.uid();
begin
  if v_sender is null then
    return new;
  end if;
  if new.sender_id is distinct from v_sender then
    raise exception 'sender must be the current user' using errcode = '42501';
  end if;
  if btrim(coalesce(new.content, '')) = '' then
    raise exception 'message cannot be empty' using errcode = '22023';
  end if;
  if char_length(new.content) > 4000 then
    raise exception 'message too long' using errcode = '22023';
  end if;
  if new.scheduled_at <= now() then
    raise exception 'scheduled time must be in the future' using errcode = '22023';
  end if;
  if not exists (
    select 1 from public.conversation_participants cp
     where cp.conversation_id = new.conversation_id and cp.user_id = new.sender_id
  ) then
    raise exception 'sender is not a participant in this conversation'
      using errcode = '42501';
  end if;
  if public.is_direct_message_conversation(new.conversation_id) then
    if exists (
      select 1 from public.dm_message_requests r
       where r.conversation_id = new.conversation_id
         and (r.status = 'declined'
              or (r.status = 'pending' and r.recipient_id = new.sender_id))
    ) then
      raise exception 'message request is not accepted' using errcode = '42501';
    end if;
    if exists (
      select 1 from public.conversation_participants cp
      join public.blocked_users b
        on (b.blocker_id = new.sender_id and b.blocked_id = cp.user_id)
        or (b.blocked_id = new.sender_id and b.blocker_id = cp.user_id)
       where cp.conversation_id = new.conversation_id and cp.user_id <> new.sender_id
    ) then
      raise exception 'cannot message this user' using errcode = '42501';
    end if;
  end if;
  if new.reply_to_id is not null and not exists (
    select 1 from public.messages m
     where m.id = new.reply_to_id and m.conversation_id = new.conversation_id
  ) then
    raise exception 'reply must be in the same conversation' using errcode = '22023';
  end if;
  return new;
end;
$$;
revoke all on function public.validate_scheduled_message() from public, anon, authenticated;
do $scheduled_trigger$
begin
  if to_regclass('public.scheduled_messages') is not null then
    drop trigger if exists validate_scheduled_message on public.scheduled_messages;
    create trigger validate_scheduled_message
      before insert on public.scheduled_messages
      for each row execute function public.validate_scheduled_message();
  end if;
end
$scheduled_trigger$;

create or replace function public.dispatch_scheduled_messages()
returns integer
language plpgsql security definer set search_path = ''
as $$
declare
  job record;
  next_attempts integer;
  v_next_attempt_at timestamptz;
  sent integer := 0;
begin
  for job in
    select * from public.scheduled_messages
     where next_attempt_at <= now()
     order by scheduled_at
     for update skip locked
  loop
    begin
      if btrim(job.content) = '' or char_length(job.content) > 4000 then
        raise exception 'invalid scheduled content';
      end if;
      if not exists (
        select 1 from public.conversation_participants cp
         where cp.conversation_id = job.conversation_id and cp.user_id = job.sender_id
      ) then
        delete from public.scheduled_messages where id = job.id;
        continue;
      end if;

      -- Keep the dedicated scheduled-send budget. The message insert guard
      -- remains the final authority for request, block, reply, and membership.
      begin
        perform public.check_scheduled_message_rate(job.sender_id);
      exception when others then
        v_next_attempt_at := to_timestamp(
          ((extract(epoch from now())::bigint / 60 + 1) * 60)::double precision
        );
        update public.scheduled_messages
           set next_attempt_at = v_next_attempt_at
         where id = job.id;
        continue;
      end;

      perform set_config('bro.scheduled_dispatch', 'on', true);
      insert into public.messages
        (id, conversation_id, sender_id, content, content_format, created_at, reply_to_id)
      values
        (gen_random_uuid(), job.conversation_id, job.sender_id, job.content,
         'legacy_plaintext', now(), job.reply_to_id);
      perform set_config('bro.scheduled_dispatch', '', true);
      delete from public.scheduled_messages where id = job.id;
      sent := sent + 1;
    exception when others then
      perform set_config('bro.scheduled_dispatch', '', true);
      v_next_attempt_at := now() + interval '1 minute';
      update public.scheduled_messages
         set next_attempt_at = v_next_attempt_at
       where id = job.id;
    end;
  end loop;
  return sent;
end;
$$;
revoke all on function public.dispatch_scheduled_messages() from public, anon, authenticated;
grant execute on function public.dispatch_scheduled_messages() to service_role;

-- Push delivery is intentionally not replaced here. The existing
-- bro_queue_message_push trigger claims bro_push_events before the legacy
-- dispatch_message_push fallback checks that claim; bro_queue_call_push is a
-- separate call-session path. Message authorization happens in the BEFORE
-- INSERT guard above, so no push-trigger change is needed for requests.

notify pgrst, 'reload schema';
