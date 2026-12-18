-- ============================================================
-- Private Groups: replace legacy Circles
--
-- Groups are private, invite-only spaces backed by a normal conversation.
-- Legacy Circles data is migrated in place so existing memberships and
-- messages survive. Legacy tables/functions are intentionally left intact
-- but dormant for backwards-compatible SQL tests and rollback safety.
-- ============================================================

create table if not exists public.groups (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 1 and 100),
  description text check (description is null or char_length(description) <= 500),
  avatar_path text check (avatar_path is null or char_length(avatar_path) <= 512),
  owner_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.group_members (
  group_id uuid not null references public.groups(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member' check (role in ('owner', 'admin', 'member')),
  joined_at timestamptz not null default now(),
  primary key (group_id, user_id)
);

create table if not exists public.group_invites (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups(id) on delete cascade,
  invitee_id uuid not null references auth.users(id) on delete cascade,
  inviter_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending', 'accepted', 'declined', 'revoked')),
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  unique (group_id, invitee_id),
  check (invitee_id <> inviter_id)
);

create table if not exists public.group_conversations (
  group_id uuid primary key references public.groups(id) on delete cascade,
  conversation_id uuid not null unique references public.conversations(id) on delete cascade
);

create index if not exists group_members_user_idx
  on public.group_members (user_id, joined_at desc);
create index if not exists group_invites_invitee_idx
  on public.group_invites (invitee_id, status, created_at desc);
create index if not exists group_invites_group_idx
  on public.group_invites (group_id, status);

-- Membership helpers keep RLS policies non-recursive while only answering
-- questions about auth.uid().
create or replace function public.is_group_member(p_group_id uuid)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.group_members gm
    where gm.group_id = p_group_id and gm.user_id = auth.uid()
  );
$$;

create or replace function public.is_group_admin(p_group_id uuid)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.group_members gm
    where gm.group_id = p_group_id
      and gm.user_id = auth.uid()
      and gm.role in ('owner', 'admin')
  );
$$;

revoke all on function public.is_group_member(uuid), public.is_group_admin(uuid)
  from public, anon;
grant execute on function public.is_group_member(uuid), public.is_group_admin(uuid)
  to authenticated;

-- ---------- Migrate legacy Circles ----------
insert into public.groups (id, name, description, avatar_path, owner_id, created_at, updated_at)
select c.id, c.name, c.description, c.avatar_path,
       coalesce(
         c.creator_id,
         (select cp.user_id from public.circle_participants cp
           where cp.circle_id = c.id
           order by cp.is_admin desc nulls last, cp.joined_at
           limit 1)
       ),
       c.created_at, c.updated_at
from public.circles c
where coalesce(
        c.creator_id,
        (select cp.user_id from public.circle_participants cp
          where cp.circle_id = c.id
          order by cp.is_admin desc nulls last, cp.joined_at
          limit 1)
      ) is not null
on conflict (id) do nothing;

insert into public.group_members (group_id, user_id, role, joined_at)
select cp.circle_id, cp.user_id,
       case
         when cp.user_id = g.owner_id then 'owner'
         when cp.is_admin is true then 'admin'
         else 'member'
       end,
       cp.joined_at
from public.circle_participants cp
join public.groups g on g.id = cp.circle_id
on conflict (group_id, user_id) do update
  set role = case
    when excluded.role = 'owner' then 'owner'
    when coalesce(public.group_members.role, '') = 'owner' then 'owner'
    when excluded.role = 'admin' then 'admin'
    else public.group_members.role
  end;

insert into public.group_members (group_id, user_id, role, joined_at)
select g.id, g.owner_id, 'owner', g.created_at
from public.groups g
on conflict (group_id, user_id) do update set role = 'owner';

insert into public.group_invites (id, group_id, invitee_id, inviter_id, status, created_at, responded_at)
select i.id, i.circle_id, i.invitee_id, i.inviter_id,
       case
         when i.status = 'pending' and exists (
           select 1 from public.group_members gm
           where gm.group_id = i.circle_id and gm.user_id = i.invitee_id
         ) then 'accepted'
         else i.status
       end,
       i.created_at,
       i.responded_at
from public.circle_invites i
join public.groups g on g.id = i.circle_id
on conflict (group_id, invitee_id) do nothing;

-- Reuse valid legacy conversation links. A conversation may only belong to
-- one group; invalid/dangling links are ignored and replaced below.
insert into public.group_conversations (group_id, conversation_id)
select distinct on (e.circle_id) e.circle_id, e.conversation_id
from public.conversation_participants_extra e
join public.groups g on g.id = e.circle_id
join public.conversations c on c.id = e.conversation_id
where e.circle_id is not null
  and not exists (
    select 1 from public.conversation_participants_extra e2
    where e2.conversation_id = e.conversation_id
      and e2.circle_id is not null
      and e2.circle_id <> e.circle_id
      and e2.circle_id::text < e.circle_id::text
  )
order by e.circle_id, e.conversation_id
on conflict do nothing;

do $$
declare
  v_group_id uuid;
  v_conv_id uuid;
begin
  for v_group_id in
    select g.id from public.groups g
    where not exists (
      select 1 from public.group_conversations gc where gc.group_id = g.id
    )
  loop
    insert into public.conversations default values returning id into v_conv_id;
    insert into public.group_conversations (group_id, conversation_id)
      values (v_group_id, v_conv_id);
  end loop;
end $$;

-- A migrated/linked group conversation is private to current group members.
delete from public.conversation_participants cp
using public.group_conversations gc
where gc.conversation_id = cp.conversation_id
  and not exists (
    select 1 from public.group_members gm
    where gm.group_id = gc.group_id and gm.user_id = cp.user_id
  );

insert into public.conversation_participants (conversation_id, user_id)
select gc.conversation_id, gm.user_id
from public.group_conversations gc
join public.group_members gm on gm.group_id = gc.group_id
on conflict do nothing;

-- ---------- RLS ----------
alter table public.groups enable row level security;
alter table public.group_members enable row level security;
alter table public.group_invites enable row level security;
alter table public.group_conversations enable row level security;

revoke all on public.groups, public.group_members, public.group_invites,
  public.group_conversations from public, anon, authenticated;
grant select on public.groups, public.group_members, public.group_invites,
  public.group_conversations to authenticated;

drop policy if exists "Group members read groups" on public.groups;
create policy "Group members read groups" on public.groups
  for select to authenticated using (public.is_group_member(id));

drop policy if exists "Group members read membership" on public.group_members;
create policy "Group members read membership" on public.group_members
  for select to authenticated using (public.is_group_member(group_id));

drop policy if exists "Group invite participants read" on public.group_invites;
create policy "Group invite participants read" on public.group_invites
  for select to authenticated using (
    invitee_id = (select auth.uid())
    or inviter_id = (select auth.uid())
    or public.is_group_admin(group_id)
  );

drop policy if exists "Group members read conversations" on public.group_conversations;
create policy "Group members read conversations" on public.group_conversations
  for select to authenticated using (public.is_group_member(group_id));

-- ---------- RPCs ----------
create or replace function public.create_group(
  p_name text,
  p_description text default null,
  p_avatar_path text default null
) returns uuid
language plpgsql volatile security definer set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_name text := btrim(coalesce(p_name, ''));
  v_description text := nullif(btrim(coalesce(p_description, '')), '');
  v_avatar text := nullif(btrim(coalesce(p_avatar_path, '')), '');
  v_group_id uuid;
  v_conv_id uuid;
begin
  if me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  if char_length(v_name) < 1 or char_length(v_name) > 100 then
    raise exception using errcode = '22023', message = 'Invalid group name';
  end if;
  if v_description is not null and char_length(v_description) > 500 then
    raise exception using errcode = '22023', message = 'Description is too long';
  end if;
  if v_avatar is not null and char_length(v_avatar) > 512 then
    raise exception using errcode = '22023', message = 'Avatar path is too long';
  end if;

  insert into public.groups (name, description, avatar_path, owner_id)
  values (v_name, v_description, v_avatar, me)
  returning id into v_group_id;

  insert into public.group_members (group_id, user_id, role)
  values (v_group_id, me, 'owner');

  insert into public.conversations default values returning id into v_conv_id;
  insert into public.group_conversations (group_id, conversation_id)
  values (v_group_id, v_conv_id);
  insert into public.conversation_participants (conversation_id, user_id)
  values (v_conv_id, me);

  return v_group_id;
end $$;

-- Null arguments mean "leave unchanged"; an empty string clears nullable text.
create or replace function public.update_group(
  p_group_id uuid,
  p_name text default null,
  p_description text default null,
  p_avatar_path text default null
) returns void
language plpgsql volatile security definer set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_name text := case when p_name is null then null else btrim(p_name) end;
  v_description text := case when p_description is null then null
    else nullif(btrim(p_description), '') end;
  v_avatar text := case when p_avatar_path is null then null
    else nullif(btrim(p_avatar_path), '') end;
begin
  if me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  perform 1 from public.groups g where g.id = p_group_id for update;
  if not found then
    raise exception using errcode = '42501', message = 'Group unavailable';
  end if;
  if not public.is_group_admin(p_group_id) then
    raise exception using errcode = '42501', message = 'Only group admins can edit';
  end if;
  if v_name is not null and (char_length(v_name) < 1 or char_length(v_name) > 100) then
    raise exception using errcode = '22023', message = 'Invalid group name';
  end if;
  if v_description is not null and char_length(v_description) > 500 then
    raise exception using errcode = '22023', message = 'Description is too long';
  end if;
  if v_avatar is not null and char_length(v_avatar) > 512 then
    raise exception using errcode = '22023', message = 'Avatar path is too long';
  end if;

  update public.groups g
  set name = coalesce(v_name, g.name),
      description = case when p_description is null then g.description else v_description end,
      avatar_path = case when p_avatar_path is null then g.avatar_path else v_avatar end,
      updated_at = now()
  where g.id = p_group_id;
end $$;

create or replace function public.delete_group(p_group_id uuid)
returns void
language plpgsql volatile security definer set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_owner uuid;
  v_conv_id uuid;
begin
  if me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  select g.owner_id into v_owner from public.groups g
  where g.id = p_group_id for update;
  if not found then
    raise exception using errcode = '42501', message = 'Group unavailable';
  end if;
  if v_owner <> me then
    raise exception using errcode = '42501', message = 'Only the owner can delete this group';
  end if;

  select gc.conversation_id into v_conv_id
  from public.group_conversations gc where gc.group_id = p_group_id;

  delete from public.groups g where g.id = p_group_id;
  if v_conv_id is not null then
    delete from public.conversations c where c.id = v_conv_id;
  end if;
end $$;

create or replace function public.leave_group(p_group_id uuid)
returns void
language plpgsql volatile security definer set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_owner uuid;
  v_conv_id uuid;
begin
  if me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  select g.owner_id into v_owner from public.groups g
  where g.id = p_group_id for update;
  if not found or not public.is_group_member(p_group_id) then
    raise exception using errcode = '42501', message = 'Group unavailable';
  end if;
  if v_owner = me then
    raise exception using errcode = '42501', message = 'Transfer ownership before leaving';
  end if;

  delete from public.group_members gm
  where gm.group_id = p_group_id and gm.user_id = me;
  delete from public.group_invites gi
  where gi.group_id = p_group_id and gi.invitee_id = me and gi.status = 'pending';
  select gc.conversation_id into v_conv_id
  from public.group_conversations gc where gc.group_id = p_group_id;
  if v_conv_id is not null then
    delete from public.conversation_participants cp
    where cp.conversation_id = v_conv_id and cp.user_id = me;
  end if;
end $$;

create or replace function public.transfer_group_ownership(
  p_group_id uuid,
  p_new_owner_id uuid
) returns void
language plpgsql volatile security definer set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_owner uuid;
  v_role text;
begin
  if me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  select g.owner_id into v_owner from public.groups g
  where g.id = p_group_id for update;
  if not found then
    raise exception using errcode = '42501', message = 'Group unavailable';
  end if;
  if v_owner <> me then
    raise exception using errcode = '42501', message = 'Only the owner can transfer ownership';
  end if;
  if p_new_owner_id is null or p_new_owner_id = me then
    raise exception using errcode = '22023', message = 'Choose another group member';
  end if;
  select gm.role into v_role from public.group_members gm
  where gm.group_id = p_group_id and gm.user_id = p_new_owner_id for update;
  if v_role is null then
    raise exception using errcode = '42501', message = 'New owner must be a group member';
  end if;

  update public.groups g
  set owner_id = p_new_owner_id, updated_at = now()
  where g.id = p_group_id;
  update public.group_members gm
  set role = 'owner'
  where gm.group_id = p_group_id and gm.user_id = p_new_owner_id;
  update public.group_members gm
  set role = 'admin'
  where gm.group_id = p_group_id and gm.user_id = me;
end $$;

create or replace function public.set_group_member_role(
  p_group_id uuid,
  p_user_id uuid,
  p_role text
) returns void
language plpgsql volatile security definer set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_owner uuid;
  v_target_role text;
begin
  if me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  if p_role is null or p_role not in ('admin', 'member') then
    raise exception using errcode = '22023', message = 'Invalid member role';
  end if;
  select g.owner_id into v_owner from public.groups g
  where g.id = p_group_id for update;
  if not found then
    raise exception using errcode = '42501', message = 'Group unavailable';
  end if;
  if v_owner <> me then
    raise exception using errcode = '42501', message = 'Only the owner can change roles';
  end if;
  if p_user_id is null then
    raise exception using errcode = '22023', message = 'Choose a group member';
  end if;
  select gm.role into v_target_role from public.group_members gm
  where gm.group_id = p_group_id and gm.user_id = p_user_id for update;
  if v_target_role is null then
    raise exception using errcode = '42501', message = 'User is not a member';
  end if;
  if v_target_role = 'owner' then
    raise exception using errcode = '42501', message = 'Cannot change the owner role';
  end if;

  update public.group_members gm
  set role = p_role
  where gm.group_id = p_group_id and gm.user_id = p_user_id;
end $$;

create or replace function public.remove_group_member(
  p_group_id uuid,
  p_user_id uuid
) returns void
language plpgsql volatile security definer set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_owner uuid;
  v_caller_role text;
  v_target_role text;
  v_conv_id uuid;
begin
  if me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  select g.owner_id into v_owner from public.groups g
  where g.id = p_group_id for update;
  if not found then
    raise exception using errcode = '42501', message = 'Group unavailable';
  end if;
  select gm.role into v_caller_role from public.group_members gm
  where gm.group_id = p_group_id and gm.user_id = me;
  if v_caller_role is null or v_caller_role not in ('owner', 'admin') then
    raise exception using errcode = '42501', message = 'Only group admins can remove members';
  end if;
  if p_user_id is null or p_user_id = me then
    raise exception using errcode = '22023', message = 'Choose another group member';
  end if;
  select gm.role into v_target_role from public.group_members gm
  where gm.group_id = p_group_id and gm.user_id = p_user_id for update;
  if v_target_role is null then
    raise exception using errcode = '42501', message = 'User is not a member';
  end if;
  if v_target_role = 'owner' or p_user_id = v_owner then
    raise exception using errcode = '42501', message = 'The owner cannot be removed';
  end if;
  if v_caller_role = 'admin' and v_target_role <> 'member' then
    raise exception using errcode = '42501', message = 'Only the owner can remove admins';
  end if;

  delete from public.group_members gm
  where gm.group_id = p_group_id and gm.user_id = p_user_id;
  delete from public.group_invites gi
  where gi.group_id = p_group_id and gi.invitee_id = p_user_id and gi.status = 'pending';
  select gc.conversation_id into v_conv_id
  from public.group_conversations gc where gc.group_id = p_group_id;
  if v_conv_id is not null then
    delete from public.conversation_participants cp
    where cp.conversation_id = v_conv_id and cp.user_id = p_user_id;
  end if;
end $$;

create or replace function public.invite_to_group(
  p_group_id uuid,
  p_user_id uuid
) returns uuid
language plpgsql volatile security definer set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_invite_id uuid;
begin
  if me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  if p_user_id is null or p_user_id = me then
    raise exception using errcode = '22023', message = 'Choose another user';
  end if;
  if not exists (select 1 from public.groups g where g.id = p_group_id) then
    raise exception using errcode = '42501', message = 'Group unavailable';
  end if;
  if not public.is_group_admin(p_group_id) then
    raise exception using errcode = '42501', message = 'Only group admins can invite';
  end if;
  if not exists (select 1 from auth.users u where u.id = p_user_id) then
    raise exception using errcode = '22023', message = 'User not found';
  end if;
  if exists (
    select 1 from public.group_members gm
    where gm.group_id = p_group_id and gm.user_id = p_user_id
  ) then
    raise exception using errcode = '22023', message = 'Already a member';
  end if;
  if exists (
    select 1 from public.blocked_users b
    where (b.blocker_id = me and b.blocked_id = p_user_id)
       or (b.blocker_id = p_user_id and b.blocked_id = me)
  ) then
    raise exception using errcode = '42501', message = 'Invite unavailable';
  end if;

  insert into public.group_invites
    (group_id, invitee_id, inviter_id, status, created_at, responded_at)
  values (p_group_id, p_user_id, me, 'pending', now(), null)
  on conflict (group_id, invitee_id) do update
    set inviter_id = excluded.inviter_id,
        status = 'pending',
        created_at = excluded.created_at,
        responded_at = null
  returning id into v_invite_id;
  return v_invite_id;
end $$;

create or replace function public.accept_group_invite(p_invite_id uuid)
returns void
language plpgsql volatile security definer set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_invite public.group_invites;
  v_conv_id uuid;
begin
  if me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  select * into v_invite from public.group_invites gi
  where gi.id = p_invite_id for update;
  if not found or v_invite.invitee_id <> me or v_invite.status <> 'pending' then
    raise exception using errcode = '42501', message = 'Invite unavailable';
  end if;
  if exists (
    select 1 from public.blocked_users b
    where (b.blocker_id = v_invite.inviter_id and b.blocked_id = me)
       or (b.blocker_id = me and b.blocked_id = v_invite.inviter_id)
  ) then
    raise exception using errcode = '42501', message = 'Invite unavailable';
  end if;

  insert into public.group_members (group_id, user_id, role)
  values (v_invite.group_id, me, 'member')
  on conflict (group_id, user_id) do nothing;

  select gc.conversation_id into v_conv_id
  from public.group_conversations gc where gc.group_id = v_invite.group_id;
  if v_conv_id is null then
    insert into public.conversations default values returning id into v_conv_id;
    insert into public.group_conversations (group_id, conversation_id)
      values (v_invite.group_id, v_conv_id);
    insert into public.conversation_participants (conversation_id, user_id)
      select v_conv_id, gm.user_id from public.group_members gm
      where gm.group_id = v_invite.group_id
      on conflict do nothing;
  else
    insert into public.conversation_participants (conversation_id, user_id)
      values (v_conv_id, me)
      on conflict do nothing;
  end if;

  update public.group_invites gi
  set status = 'accepted', responded_at = now()
  where gi.id = p_invite_id;
end $$;

create or replace function public.decline_group_invite(p_invite_id uuid)
returns void
language plpgsql volatile security definer set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_invite public.group_invites;
begin
  if me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  select * into v_invite from public.group_invites gi
  where gi.id = p_invite_id for update;
  if not found or v_invite.invitee_id <> me or v_invite.status <> 'pending' then
    raise exception using errcode = '42501', message = 'Invite unavailable';
  end if;
  update public.group_invites gi
  set status = 'declined', responded_at = now()
  where gi.id = p_invite_id;
end $$;

create or replace function public.revoke_group_invite(p_invite_id uuid)
returns void
language plpgsql volatile security definer set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_invite public.group_invites;
begin
  if me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  select * into v_invite from public.group_invites gi
  where gi.id = p_invite_id for update;
  if not found or v_invite.status <> 'pending'
     or not public.is_group_admin(v_invite.group_id) then
    raise exception using errcode = '42501', message = 'Invite unavailable';
  end if;
  update public.group_invites gi
  set status = 'revoked', responded_at = now()
  where gi.id = p_invite_id;
end $$;

create or replace function public.get_my_groups()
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
language sql stable security definer set search_path = ''
as $$
  select g.id, g.name, g.description, g.avatar_path, g.owner_id,
         g.created_at, g.updated_at,
         (select count(*)::int from public.group_members gm2
           where gm2.group_id = g.id) as member_count,
         gm.role as my_role,
         gc.conversation_id
  from public.group_members gm
  join public.groups g on g.id = gm.group_id
  left join public.group_conversations gc on gc.group_id = g.id
  where gm.user_id = auth.uid()
  order by g.created_at desc;
$$;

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
language sql stable security definer set search_path = ''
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

create or replace function public.get_group_members(p_group_id uuid)
returns table (
  user_id uuid,
  display_name text,
  username text,
  avatar_url text,
  joined_at timestamptz,
  role text
)
language sql stable security definer set search_path = ''
as $$
  select gm.user_id,
         coalesce(nullif(vp.display_name, ''), vp.username, 'Member') as display_name,
         coalesce(vp.username, '') as username,
         vp.avatar_url,
         gm.joined_at,
         gm.role
  from public.group_members gm
  left join public.visible_profiles vp on vp.id = gm.user_id
  where gm.group_id = p_group_id
    and public.is_group_member(p_group_id)
  order by case gm.role when 'owner' then 0 when 'admin' then 1 else 2 end,
           gm.joined_at;
$$;

create or replace function public.group_pending_invites()
returns table (
  invite_id uuid,
  group_id uuid,
  group_name text,
  avatar_path text,
  inviter_name text,
  created_at timestamptz
)
language sql volatile security definer set search_path = ''
as $$
  select i.id, g.id, g.name, g.avatar_path,
         coalesce(nullif(p.display_name, ''), p.username, 'Someone') as inviter_name,
         i.created_at
  from public.group_invites i
  join public.groups g on g.id = i.group_id
  left join public.visible_profiles p on p.id = i.inviter_id
  where i.invitee_id = auth.uid() and i.status = 'pending'
  order by i.created_at desc;
$$;

create or replace function public.group_invites_for_group(p_group_id uuid)
returns table (
  invite_id uuid,
  invitee_id uuid,
  invitee_name text,
  created_at timestamptz
)
language sql volatile security definer set search_path = ''
as $$
  select i.id, i.invitee_id,
         coalesce(nullif(p.display_name, ''), p.username, 'Someone') as invitee_name,
         i.created_at
  from public.group_invites i
  left join public.visible_profiles p on p.id = i.invitee_id
  where i.group_id = p_group_id
    and i.status = 'pending'
    and public.is_group_admin(p_group_id)
  order by i.created_at desc;
$$;

create or replace function public.get_group_for_conversation(
  p_conversation_id uuid
) returns table (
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
language sql stable security definer set search_path = ''
as $$
  select g.id, g.name, g.description, g.avatar_path, g.owner_id,
         g.created_at, g.updated_at,
         (select count(*)::int from public.group_members gm2
           where gm2.group_id = g.id) as member_count,
         gm.role as my_role,
         gc.conversation_id
  from public.group_conversations gc
  join public.groups g on g.id = gc.group_id
  join public.group_members gm
    on gm.group_id = g.id and gm.user_id = auth.uid()
  where gc.conversation_id = p_conversation_id;
$$;

-- Unified conversation list: one row per conversation, with explicit group
-- identity and no misleading peer identity for group conversations.
drop view if exists public.conversations_with_missed_calls;
drop function if exists public.get_conversations_for_user();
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
  group_avatar_path text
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
         g.avatar_path as group_avatar_path
  from public.converse_rows c
  left join public.group_conversations gc on gc.conversation_id = c.conversation_id
  left join public.groups g on g.id = gc.group_id;
$$;
grant execute on function public.get_conversations_for_user() to authenticated;

drop function if exists public.get_all_conversations_for_user();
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
  group_avatar_path text
)
language sql stable security definer set search_path = ''
as $$
  select * from public.get_conversations_for_user();
$$;
grant execute on function public.get_all_conversations_for_user() to authenticated;

-- Preserve the missed-call helper view now that the list RPC has a wider
-- group-aware contract.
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

revoke all on function
  public.create_group(text, text, text),
  public.update_group(uuid, text, text, text),
  public.delete_group(uuid),
  public.leave_group(uuid),
  public.transfer_group_ownership(uuid, uuid),
  public.set_group_member_role(uuid, uuid, text),
  public.remove_group_member(uuid, uuid),
  public.invite_to_group(uuid, uuid),
  public.accept_group_invite(uuid),
  public.decline_group_invite(uuid),
  public.revoke_group_invite(uuid),
  public.get_my_groups(),
  public.get_group(uuid),
  public.get_group_members(uuid),
  public.group_pending_invites(),
  public.group_invites_for_group(uuid),
  public.get_group_for_conversation(uuid)
  from public, anon;
grant execute on function
  public.create_group(text, text, text),
  public.update_group(uuid, text, text, text),
  public.delete_group(uuid),
  public.leave_group(uuid),
  public.transfer_group_ownership(uuid, uuid),
  public.set_group_member_role(uuid, uuid, text),
  public.remove_group_member(uuid, uuid),
  public.invite_to_group(uuid, uuid),
  public.accept_group_invite(uuid),
  public.decline_group_invite(uuid),
  public.revoke_group_invite(uuid),
  public.get_my_groups(),
  public.get_group(uuid),
  public.get_group_members(uuid),
  public.group_pending_invites(),
  public.group_invites_for_group(uuid),
  public.get_group_for_conversation(uuid)
  to authenticated;

-- Group avatars use the public avatars bucket under groups/<group-id>/.
-- Storage is optional in isolated SQL test databases, so guard the policies.
do $$
declare
  has_avatars_bucket boolean := false;
begin
  if to_regclass('storage.objects') is not null
     and to_regclass('storage.buckets') is not null then
    execute $check$select exists (select 1 from storage.buckets where id = 'avatars')$check$
      into has_avatars_bucket;
  end if;
  if has_avatars_bucket then
    execute $policy$
      drop policy if exists "Group admins manage group avatars" on storage.objects;
      create policy "Group admins manage group avatars"
        on storage.objects for all to authenticated
        using (
          bucket_id = 'avatars'
          and (storage.foldername(name))[1] = 'groups'
          and (storage.foldername(name))[2] ~* '^[0-9a-f-]{36}$'
          and public.is_group_admin(((storage.foldername(name))[2])::uuid)
        )
        with check (
          bucket_id = 'avatars'
          and (storage.foldername(name))[1] = 'groups'
          and (storage.foldername(name))[2] ~* '^[0-9a-f-]{36}$'
          and public.is_group_admin(((storage.foldername(name))[2])::uuid)
        );
    $policy$;
  end if;
end $$;

-- Realtime: group metadata/membership/invite changes trigger UI refetches.
do $$
declare
  t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['groups', 'group_members', 'group_invites', 'group_conversations'] loop
      if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
      ) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;
