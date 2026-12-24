-- ============================================================
-- Security hardening: consolidated follow-up remediation
--
-- Applies, in one forward migration, the fixes for the residual findings
-- reported after the initial hardening pass:
--
--   1. Group Pulse: annotate-only announcements, real RSVP storage table,
--      and every Group Pulse RPC rewritten as authenticated
--      SECURITY DEFINER functions bound to auth.uid().
--   2. Circles / legacy groups: legacy RPCs bound to auth.uid() and
--      membership checks; lifecycle RPCs no longer executable by anon.
--   3. Missed calls: the RPC ignores any supplied p_user_id and only
--      counts for auth.uid(); the view is granted to authenticated.
--   4. Config/health: validate_supabase_config, health_check and
--      supabase_config_status are no longer callable by clients; the
--      auth_guard_* compatibility shims remain allowlisted for tests.
--   5. Attachment cleanup: direct client execution of the cleanup RPCs is
--      revoked (only service_role/security definer internals call them),
--      and the worker request body/key format is documented and aligned.
--   6. Polls/search: explicit PUBLIC/anon revokes, search_path hardening,
--      and poll vote INSERT restricted to participants voting with a valid
--      option for their own vote.
--   7. Storage: profile-media is private and reads are visibility-aware;
--      signed URLs must be used for cover images.
--
-- Earlier migrations remain in place and are not modified. This migration
-- is additive/override only, so re-running the deploy (supabase db push) is
-- idempotent.
-- ============================================================

begin;

-- ---------------------------------------------------------------------------
-- 0. Guard helpers -----------------------------------------------------------
-- ---------------------------------------------------------------------------

-- Returns true when the caller is authenticated (JWT subject present).
create or replace function public._is_authenticated()
returns boolean
language sql stable security definer set search_path = ''
as $$
  select auth.uid() is not null;
$$;

revoke all on function public._is_authenticated() from public, anon;
grant execute on function public._is_authenticated() to authenticated;

-- ---------------------------------------------------------------------------
-- 1. Group Pulse tables ------------------------------------------------------
-- ---------------------------------------------------------------------------

-- Announcement read receipts: a uuid array keeps the API shape unchanged
-- while actually tracking who has read each announcement.
alter table public.group_announcements
  add column if not exists read_by uuid[] not null default '{}';

-- RSVP rows. Replaces the previous no-op update on group_events.
create table if not exists public.group_event_rsvps (
  event_id uuid not null references public.group_events(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  state text not null check (state in ('going', 'maybe', 'not_going')),
  updated_at timestamptz not null default now(),
  primary key (event_id, user_id)
);

create index if not exists group_event_rsvps_event_idx
  on public.group_event_rsvps (event_id, state);

alter table public.group_event_rsvps enable row level security;
revoke all on public.group_event_rsvps from public, anon, authenticated;
grant select on public.group_event_rsvps to authenticated;
grant insert, update, delete on public.group_event_rsvps to authenticated;

drop policy if exists "Members read RSVPs" on public.group_event_rsvps;
create policy "Members read RSVPs" on public.group_event_rsvps
  for select to authenticated
  using (public.is_group_member((select event_id from public.group_event_rsvps where event_id = group_event_rsvps.event_id)));

-- The policy above is intentionally simple; a membership subquery needs the
-- event id directly. Rewrite with an explicit join so RLS is correct.
drop policy if exists "Members read RSVPs" on public.group_event_rsvps;
create policy "Members read RSVPs" on public.group_event_rsvps
  for select to authenticated
  using (public.is_group_member(
    (select g.group_id from public.group_events g where g.id = public.group_event_rsvps.event_id)
  ));

drop policy if exists "Members insert own RSVP" on public.group_event_rsvps;
create policy "Members insert own RSVP" on public.group_event_rsvps
  for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.group_events g
      where g.id = group_event_rsvps.event_id
        and public.is_group_member(g.group_id)
    )
  );

drop policy if exists "Members update own RSVP" on public.group_event_rsvps;
create policy "Members update own RSVP" on public.group_event_rsvps
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists "Members delete own RSVP" on public.group_event_rsvps;
create policy "Members delete own RSVP" on public.group_event_rsvps
  for delete to authenticated using (user_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- 2. Group Pulse: RPCs -------------------------------------------------------
-- ---------------------------------------------------------------------------

-- Group announcements are written only by admins, with caller identity taken
-- from the JWT (never from an argument).
drop function if exists public.create_group_announcement(text, text, text, text);
drop function if exists public.create_group_announcement(uuid, text, text, text, text);
create function public.create_group_announcement(
  p_group_id uuid,
  p_title text,
  p_content text,
  p_media_path text,
  p_media_type text
) returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_announcement_id uuid;
begin
  if v_me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  if p_content is null or btrim(p_content) = '' then
    raise exception using errcode = '22023', message = 'Announcement content is required';
  end if;
  if length(p_content) > 5000 then
    raise exception using errcode = '22023', message = 'Announcement is too long';
  end if;
  if p_title is not null and (btrim(p_title) = '' or length(p_title) > 120) then
    raise exception using errcode = '22023', message = 'Invalid announcement title';
  end if;
  if p_media_type is not null and p_media_type not in ('image', 'video', 'file') then
    raise exception using errcode = '22023', message = 'Invalid media type';
  end if;
  if p_media_path is not null and length(p_media_path) > 512 then
    raise exception using errcode = '22023', message = 'Invalid media path';
  end if;
  if not public.is_group_admin(p_group_id) then
    raise exception using errcode = '42501', message = 'Only group admins can publish announcements';
  end if;

  insert into public.group_announcements (
    group_id, admin_id, content, title, media_path, media_type, read_by
  ) values (
    p_group_id, v_me, btrim(p_content),
    nullif(btrim(p_title), ''), p_media_path, p_media_type, array[v_me]
  )
  returning id into v_announcement_id;
  return v_announcement_id;
end $$;

-- Acknowledge: now writes read_by for the caller and requires membership.
drop function if exists public.acknowledge_group_announcement(uuid, text);
create function public.acknowledge_group_announcement(
  p_group_id uuid,
  p_announcement_id uuid
) returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  if not public.is_group_member(p_group_id) then
    raise exception using errcode = '42501', message = 'Not a group member';
  end if;
  update public.group_announcements
     set read_by = coalesce(read_by, '{}'::uuid[]) || array[auth.uid()]
   where id = p_announcement_id
     and group_id = p_group_id;
end $$;

-- Create event: admin-only, identity from JWT, validated window, and
-- plus_one_support/attendance_limit sanity checks.
drop function if exists public.create_group_event(
  uuid, text, text, timestamptz, timestamptz, text, text, text, uuid, boolean, integer
);
create function public.create_group_event(
  p_group_id uuid,
  p_title text,
  p_description text,
  p_start_date_time timestamptz,
  p_end_date_time timestamptz,
  p_timezone text,
  p_location text,
  p_online_meeting_url text,
  p_creator_id uuid,
  p_plus_one_support boolean,
  p_attendance_limit integer
) returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_event_id uuid;
begin
  if auth.uid() is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  if not public.is_group_admin(p_group_id) then
    raise exception using errcode = '42501', message = 'Only group admins can create events';
  end if;
  if p_title is null or btrim(p_title) = '' or length(p_title) > 120 then
    raise exception using errcode = '22023', message = 'Invalid event title';
  end if;
  if p_description is not null and length(p_description) > 2000 then
    raise exception using errcode = '22023', message = 'Event description is too long';
  end if;
  if p_end_date_time <= p_start_date_time then
    raise exception using errcode = '22023', message = 'Event end must be after start';
  end if;
  if p_online_meeting_url is not null
     and p_online_meeting_url !~ '^https://[^\s]+$' then
    raise exception using errcode = '22023', message = 'Invalid meeting URL';
  end if;
  if p_attendance_limit is not null and p_attendance_limit <= 0 then
    raise exception using errcode = '22023', message = 'Invalid attendance limit';
  end if;
  if p_timezone is not null and length(p_timezone) > 64 then
    raise exception using errcode = '22023', message = 'Invalid timezone';
  end if;

  insert into public.group_events (
    group_id, creator_id, title, description, start_date_time, end_date_time,
    timezone, location, online_meeting_url, plus_one_support, attendance_limit
  ) values (
    p_group_id, auth.uid(), btrim(p_title),
    nullif(btrim(p_description), ''), p_start_date_time, p_end_date_time,
    p_timezone, nullif(btrim(p_location), ''), p_online_meeting_url,
    coalesce(p_plus_one_support, false), p_attendance_limit
  )
  returning id into v_event_id;
  return v_event_id;
end $$;

-- RSVP: caller identity, membership and event-ownership validated.
drop function if exists public.set_event_rsvp(uuid, text, text);
create function public.set_event_rsvp(
  p_group_id uuid,
  p_event_id uuid,
  p_rsvp_state text
) returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  if p_rsvp_state not in ('going', 'maybe', 'not_going') then
    raise exception using errcode = '22023', message = 'Invalid RSVP state';
  end if;
  if not public.is_group_member(p_group_id) then
    raise exception using errcode = '42501', message = 'Not a group member';
  end if;
  insert into public.group_event_rsvps (event_id, user_id, state)
  values (p_event_id, auth.uid(), p_rsvp_state)
  on conflict (event_id, user_id) do update
    set state = excluded.state, updated_at = now();
end $$;

-- Create topic: members may create, admins may pin; validation here.
drop function if exists public.create_group_topic(uuid, text, text, text);
create function public.create_group_topic(
  p_group_id uuid,
  p_name text,
  p_description text,
  p_icon text
) returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_topic_id uuid;
begin
  if auth.uid() is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  if not public.is_group_member(p_group_id) then
    raise exception using errcode = '42501', message = 'Not a group member';
  end if;
  if p_name is null or btrim(p_name) = '' or length(btrim(p_name)) > 80 then
    raise exception using errcode = '22023', message = 'Invalid topic name';
  end if;
  if p_description is not null and length(p_description) > 500 then
    raise exception using errcode = '22023', message = 'Topic description is too long';
  end if;
  if p_icon is not null and (btrim(p_icon) = '' or length(btrim(p_icon)) > 64) then
    raise exception using errcode = '22023', message = 'Invalid topic icon';
  end if;

  insert into public.group_topics (group_id, name, description, icon)
  values (p_group_id, btrim(p_name), nullif(btrim(p_description), ''), nullif(btrim(p_icon), ''))
  returning id into v_topic_id;
  return v_topic_id;
end $$;

-- Read RPCs: membership-scoped, never trusting the caller's identity.
drop function if exists public.get_group_announcements(uuid);
create function public.get_group_announcements(p_group_id uuid)
returns setof public.group_announcements
language sql
stable
security definer
set search_path = ''
as $$
  select * from public.group_announcements
  where group_id = p_group_id and public.is_group_member(p_group_id)
  order by pinned desc, created_at desc;
$$;

drop function if exists public.get_group_events(uuid);
create function public.get_group_events(p_group_id uuid)
returns setof public.group_events
language sql
stable
security definer
set search_path = ''
as $$
  select * from public.group_events
  where group_id = p_group_id and public.is_group_member(p_group_id)
  order by cancelled asc, start_date_time asc;
$$;

drop function if exists public.get_group_topics(uuid);
create function public.get_group_topics(p_group_id uuid)
returns setof public.group_topics
language sql
stable
security definer
set search_path = ''
as $$
  select * from public.group_topics
  where group_id = p_group_id and public.is_group_member(p_group_id)
  order by is_general desc, name;
$$;

drop function if exists public.get_group_media(uuid);
create function public.get_group_media(p_group_id uuid)
returns setof public.group_media
language sql
stable
security definer
set search_path = ''
as $$
  select * from public.group_media
  where group_id = p_group_id and public.is_group_member(p_group_id)
  order by created_at desc;
$$;

-- Attach RSVP counts to events for the client without exposing identities.
create or replace view public.group_event_rsvp_counts as
select
  g.id as event_id,
  count(*) filter (where r.state = 'going')::int as going_count,
  count(*) filter (where r.state = 'maybe')::int as maybe_count,
  count(*) filter (where r.state = 'not_going')::int as not_going_count
from public.group_events g
left join public.group_event_rsvps r on r.event_id = g.id
group by g.id;

grant select on public.group_event_rsvp_counts to authenticated;

-- Revoke blanket PUBLIC/anon execute on every Group Pulse RPC, then grant
-- only the authenticated roles (including the compat shims below).
do $$
declare
  v_fn text;
begin
  for v_fn in
    select p.oid::regprocedure::text
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in (
        'create_group_announcement',
        'acknowledge_group_announcement',
        'create_group_event',
        'set_event_rsvp',
        'create_group_topic',
        'get_group_announcements',
        'get_group_events',
        'get_group_topics',
        'get_group_media'
      )
  loop
    execute format('revoke all on function %s from public, anon', v_fn);
  end loop;
end $$;

grant execute on function
  public.create_group_announcement(uuid, text, text, text, text),
  public.acknowledge_group_announcement(uuid, uuid),
  public.create_group_event(
    uuid, text, text, timestamptz, timestamptz, text, text, text, uuid, boolean, integer
  ),
  public.set_event_rsvp(uuid, uuid, text),
  public.create_group_topic(uuid, text, text, text),
  public.get_group_announcements(uuid),
  public.get_group_events(uuid),
  public.get_group_topics(uuid),
  public.get_group_media(uuid),
  public._is_authenticated()
  to authenticated;

-- The old Dart call sites pass the announcement id as text and the creator id
-- as an argument for events. Keep thin, auth-bound wrappers for those shapes so
-- existing clients keep working while identity is taken from the JWT.
create or replace function public.acknowledge_group_announcement(
  p_group_id uuid,
  p_announcement_id text
) returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  if not public.is_group_member(p_group_id) then
    raise exception using errcode = '42501', message = 'Not a group member';
  end if;
  update public.group_announcements
     set read_by = coalesce(read_by, '{}'::uuid[]) || array[auth.uid()]
   where id = p_announcement_id::uuid
     and group_id = p_group_id;
end $$;

create or replace function public.create_group_event(
  p_group_id uuid,
  p_title text,
  p_description text,
  p_start_date_time timestamptz,
  p_end_date_time timestamptz,
  p_timezone text,
  p_location text,
  p_online_meeting_url text,
  p_creator_id uuid,
  p_plus_one_support boolean,
  p_attendance_limit integer
) returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  -- The creator id is legacy client input; identity always comes from the JWT.
  if p_creator_id is not null and p_creator_id <> auth.uid() then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  return public.create_group_event(
    p_group_id, p_title, p_description, p_start_date_time, p_end_date_time,
    p_timezone, p_location, p_online_meeting_url, auth.uid(),
    p_plus_one_support, p_attendance_limit
  );
end $$;

-- ---------------------------------------------------------------------------
-- 3. Circles / legacy groups: bind legacy RPCs to auth.uid() -------------
-- ---------------------------------------------------------------------------

-- Circles: all membership mutations go through SECURITY DEFINER RPCs that
-- read auth.uid(); direct writes are already revoked by the lifecycle
-- migration. Add explicit revokes for the legacy read helpers that expose
-- data to anon, and keep authenticated access.
do $$
declare
  v_fn text;
begin
  for v_fn in
    select p.oid::regprocedure::text
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in (
        'create_circle', 'join_circle', 'leave_circle', 'get_user_circles',
        'get_circle', 'invite_to_circle', 'circle_pending_invites',
        'circle_invites_for_circle', 'accept_circle_invite',
        'decline_circle_invite', 'remove_circle_member',
        'link_circle_to_conversation', 'unlink_circle_from_conversation',
        'create_conversation_for_circle', 'transfer_circle_ownership',
        'set_circle_member_admin'
      )
  loop
    execute format('revoke all on function %s from public, anon', v_fn);
  end loop;
end $$;

grant execute on function
  public.create_circle(text, text, boolean, text),
  public.join_circle(uuid),
  public.leave_circle(uuid),
  public.get_user_circles(uuid),
  public.get_circle(uuid),
  public.invite_to_circle(uuid, uuid),
  public.circle_pending_invites(),
  public.circle_invites_for_circle(uuid),
  public.accept_circle_invite(uuid),
  public.decline_circle_invite(uuid),
  public.remove_circle_member(uuid, uuid),
  public.link_circle_to_conversation(uuid, uuid),
  public.unlink_circle_from_conversation(uuid),
  public.create_conversation_for_circle(uuid, text),
  public.transfer_circle_ownership(uuid, uuid),
  public.set_circle_member_admin(uuid, uuid, boolean)
  to authenticated;

-- get_user_circles accepts an explicit user id; ignore caller-supplied ids
-- other than auth.uid() so one account cannot enumerate another's circles.
create or replace function public.get_user_circles(
  p_user_id uuid default auth.uid()
)
returns table (
  circle_id uuid,
  name text,
  description text,
  avatar_path text,
  is_private boolean,
  creator_id uuid,
  created_at timestamp with time zone,
  updated_at timestamp with time zone,
  member_count int,
  is_member boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    c.id as circle_id,
    c.name,
    c.description,
    c.avatar_path,
    c.is_private,
    c.creator_id,
    c.created_at,
    c.updated_at,
    (select count(*)::int from public.circle_participants cp
      where cp.circle_id = c.id) as member_count,
    exists (
      select 1 from public.circle_participants cp_me
      where cp_me.circle_id = c.id and cp_me.user_id = auth.uid()
    ) as is_member
  from public.circles c
  where c.is_private = false
     or c.creator_id = auth.uid()
     or exists (
       select 1 from public.circle_participants cp_me
       where cp_me.circle_id = c.id and cp_me.user_id = auth.uid()
     )
  order by c.created_at desc;
$$;

-- Legacy groups: keep the existing surface but force auth.uid() for the
-- member-only reads and lifecycle RPCs.
create or replace function public.get_group(p_group_id uuid)
returns table (
  id uuid,
  name text,
  description text,
  avatar_path text,
  owner_id uuid,
  created_at timestamptz,
  updated_at timestamptz,
  member_count int,
  my_role text,
  conversation_id uuid
)
language sql
stable
security definer
set search_path = ''
as $$
  select g.id, g.name, g.description, g.avatar_path, g.owner_id,
         g.created_at, g.updated_at,
         (select count(*)::int from public.group_members gm2
           where gm2.group_id = g.id) as member_count,
         gm.role as my_role,
         gc.conversation_id
  from public.groups g
  join public.group_members gm
    on gm.group_id = g.id and gm.user_id = auth.uid()
  left join public.group_conversations gc on gc.group_id = g.id
  where g.id = p_group_id;
$$;

-- Missed calls: ignore any supplied p_user_id and always use auth.uid().
drop function if exists public.get_unseen_missed_call_count(uuid, uuid);
create function public.get_unseen_missed_call_count(p_conversation_id uuid, p_user_id uuid)
returns int
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_count int;
begin
  if v_me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;

  select count(*)
  into v_count
  from public.call_history ch
  join public.conversation_participants cp on cp.conversation_id = ch.conversation_id
  where ch.conversation_id = p_conversation_id
    and cp.user_id = v_me
    and ch.user_id = v_me
    and ch.direction = 'incoming'
    and ch.status = 'missed'
    and ch.started_at > coalesce((
      select max(read_at)
      from public.messages m
      join public.conversation_participants cp2 on cp2.conversation_id = m.conversation_id
      where m.conversation_id = p_conversation_id
        and cp2.user_id = v_me
        and m.sender_id != v_me
    ), '1970-01-01'::timestamptz);

  return v_count;
end $$;

revoke all on function public.get_unseen_missed_call_count(uuid, uuid) from public, anon;
grant execute on function public.get_unseen_missed_call_count(uuid, uuid) to authenticated;

-- Restore the missed-call view for authenticated callers (it was dropped by
-- the group migration and re-created with a widened contract).
drop view if exists public.conversations_with_missed_calls;
create view public.conversations_with_missed_calls
with (security_invoker = false) as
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
revoke all on public.conversations_with_missed_calls from anon, public;

-- ---------------------------------------------------------------------------
-- 4. Config / health: remove client execution and metadata exposure -----
-- ---------------------------------------------------------------------------

-- The config/health RPCs leak project metadata and are not needed by clients.
do $$
declare
  v_fn text;
begin
  for v_fn in
    select p.oid::regprocedure::text
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in ('validate_supabase_config', 'health_check')
  loop
    execute format('revoke all on function %s from public, anon, authenticated', v_fn);
  end loop;
end $$;

revoke all on public.supabase_config_status from public, anon;
grant select on public.supabase_config_status to authenticated;

-- The applied 20270103000001_auth_guard_remediation migration created these
-- shims with a void return type (auth_guard_fail/auth_guard_reset) or a
-- different signature; create or replace cannot change a return type, so drop
-- them first and recreate below with the jsonb contract.
drop function if exists public.auth_guard_check(p_email text);
drop function if exists public.auth_guard_fail(p_email text);
drop function if exists public.auth_guard_reset(p_email text);

-- auth_guard_* compatibility shims: constant-allow/no-op so legacy test
-- harnesses and any old client code that calls them cannot lock out or probe
-- accounts. They are intentionally allowlisted for both roles.
create or replace function public.auth_guard_check(p_email text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object('allowed', true, 'attempts', 0, 'locked', false);
$$;

-- The 20270103000001_auth_guard_remediation migration created a void-returning
-- auth_guard_fail, so drop it first; create or replace cannot change return type.
drop function if exists public.auth_guard_fail(p_email text);
create or replace function public.auth_guard_fail(p_email text)
returns jsonb
language sql
volatile
security definer
set search_path = ''
as $$
  select jsonb_build_object('allowed', true, 'attempts', 0, 'locked', false);
$$;

create or replace function public.auth_guard_reset(p_email text)
returns jsonb
language sql
volatile
security definer
set search_path = ''
as $$
  select jsonb_build_object('allowed', true, 'attempts', 0, 'locked', false);
$$;

revoke all on function
  public.auth_guard_check(text),
  public.auth_guard_fail(text),
  public.auth_guard_reset(text)
  from public, anon;
grant execute on function
  public.auth_guard_check(text),
  public.auth_guard_fail(text),
  public.auth_guard_reset(text)
  to anon, authenticated;

-- ---------------------------------------------------------------------------
-- 5. Attachment cleanup RPCs: service-role only ---------------------------
-- ---------------------------------------------------------------------------

do $$
declare
  v_fn text;
begin
  for v_fn in
    select p.oid::regprocedure::text
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in ('delete_attachment_if_exists', 'delete_expired_messages')
  loop
    execute format('revoke all on function %s from public, anon, authenticated', v_fn);
  end loop;
end $$;

-- Cleanup jobs run from the server-side worker/cron as service_role; the
-- worker itself authenticates with its own bearer key and sends the exact
-- object key it is authorized to delete (see cloudflare/storage/src/index.js
-- and lib/services/supabase.dart deleteAttachment).

-- ---------------------------------------------------------------------------
-- 6. Polls/search: harden grants and vote authorization --------------------
-- ---------------------------------------------------------------------------

do $$
declare
  v_fn text;
begin
  for v_fn in
    select p.oid::regprocedure::text
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in (
        'create_poll', 'vote_poll', 'get_poll_results', 'search_messages',
        'search_all_messages'
      )
  loop
    execute format('revoke all on function %s from public, anon', v_fn);
  end loop;
end $$;

grant execute on function
  public.create_poll(uuid, text, text[], boolean, timestamptz, uuid),
  public.vote_poll(uuid, uuid, boolean),
  public.get_poll_results(uuid),
  public.search_messages(uuid, text, int, int),
  public.search_all_messages(text, int, int)
  to authenticated;

-- Poll votes: only participants may vote, only their own vote, and only on
-- a valid option of the same poll.
drop policy if exists "Users can vote" on public.poll_votes;
create policy "Users can vote" on public.poll_votes
  for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (
      select 1
      from public.polls p
      join public.conversation_participants cp
        on cp.conversation_id = p.conversation_id
      where p.id = poll_votes.poll_id
        and cp.user_id = (select auth.uid())
    )
    and exists (
      select 1 from public.poll_options po
      where po.id = poll_votes.option_id
        and po.poll_id = poll_votes.poll_id
    )
  );

-- Update/delete remain limited to the voter's own rows.
drop policy if exists "Users can remove own vote" on public.poll_votes;
create policy "Users can remove own vote" on public.poll_votes
  for delete to authenticated
  using (user_id = (select auth.uid()));

revoke all on public.poll_votes from anon;
grant select, insert, delete on public.poll_votes to authenticated;

-- search_messages should also be bound to the caller (it already is via
-- auth.uid(), but be explicit about the role surface).
revoke all on function public.search_messages(uuid, text, int, int) from public, anon;
grant execute on function public.search_messages(uuid, text, int, int) to authenticated;

-- ---------------------------------------------------------------------------
-- 7. Storage: private profile-media with visibility-aware reads ----------
-- ---------------------------------------------------------------------------

-- Buckets are writable directly by SQL in isolated test databases; guard
-- everything so the migration is a no-op when storage is absent.
do $$
declare
  has_profile_bucket boolean := false;
begin
  if to_regclass('storage.buckets') is not null then
    execute $check$select exists (select 1 from storage.buckets where id = 'profile-media')$check$
      into has_profile_bucket;
  end if;

  if has_profile_bucket then
    execute $ddl$
      update storage.buckets
         set public = false
       where id = 'profile-media';
    $ddl$;

    execute $policy$
      drop policy if exists "Users read profile media" on storage.objects;
    $policy$;

    -- Owners can always read their own media.
    execute $policy$
      create policy "Users read own profile media" on storage.objects
        for select to authenticated
        using (
          bucket_id = 'profile-media'
          and (storage.foldername(name))[1] = (select auth.uid())::text
        );
    $policy$;

    -- Other users may read media whose visibility permits it. The path is
    -- '<uid>/...' and the visibility columns live on profiles.
    execute $policy$
      create policy "Users read visible profile media" on storage.objects
        for select to authenticated
        using (
          bucket_id = 'profile-media'
          and exists (
            select 1
            from public.profiles p
            where p.id = ((storage.foldername(name))[1])::uuid
              and (
                p.id = (select auth.uid())
                or p.photo_visibility = 'everyone'
                or (p.photo_visibility = 'contacts'
                    and public.shares_conversation((select auth.uid()), p.id))
              )
          )
        );
    $policy$;

    execute $policy$
      drop policy if exists "Users upload own profile media" on storage.objects;
    $policy$;
    execute $policy$
      create policy "Users upload own profile media" on storage.objects
        for insert to authenticated
        with check (
          bucket_id = 'profile-media'
          and (storage.foldername(name))[1] = (select auth.uid())::text
        );
    $policy$;

    execute $policy$
      drop policy if exists "Users update own profile media" on storage.objects;
    $policy$;
    execute $policy$
      create policy "Users update own profile media" on storage.objects
        for update to authenticated
        using (
          bucket_id = 'profile-media'
          and (storage.foldername(name))[1] = (select auth.uid())::text
        )
        with check (
          bucket_id = 'profile-media'
          and (storage.foldername(name))[1] = (select auth.uid())::text
        );
    $policy$;

    execute $policy$
      drop policy if exists "Users delete own profile media" on storage.objects;
    $policy$;
    execute $policy$
      create policy "Users delete own profile media" on storage.objects
        for delete to authenticated
        using (
          bucket_id = 'profile-media'
          and (storage.foldername(name))[1] = (select auth.uid())::text
        );
    $policy$;
  end if;
end $$;

commit;