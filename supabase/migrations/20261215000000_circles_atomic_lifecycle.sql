-- ============================================================
-- Circles: Atomic lifecycle, privacy enforcement, owner transfer, admin succession
-- Issue #155: Make Circle ownership and membership lifecycle atomic and server-enforced
-- ============================================================

-- 1. Fix create_circle to atomically add creator as admin participant
create or replace function public.create_circle(
  p_name text,
  p_description text default null,
  p_is_private boolean default false,
  p_avatar_path text default null
)
returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_circle_id uuid;
begin
  if v_me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  if p_name is null or length(trim(p_name)) < 1 or length(trim(p_name)) > 100 then
    raise exception using errcode = '22023', message = 'Invalid circle name';
  end if;

  -- Atomic: create circle and add creator as admin in single transaction
  insert into public.circles (name, description, is_private, avatar_path, creator_id)
  values (trim(p_name), p_description, p_is_private, p_avatar_path, v_me)
  returning id into v_circle_id;

  insert into public.circle_participants (circle_id, user_id, is_admin)
  values (v_circle_id, v_me, true);

  return v_circle_id;
end $$;

-- 2. Fix join_circle to enforce privacy rules (private = invite/creator only)
create or replace function public.join_circle(p_circle_id uuid)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_circle public.circles;
  v_is_invited boolean;
begin
  if v_me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;

  select * into v_circle from public.circles where id = p_circle_id;
  if not found then
    raise exception using errcode = '42501', message = 'Circle unavailable';
  end if;

  -- Creator can always join their own circle
  if v_circle.creator_id = v_me then
    insert into public.circle_participants (circle_id, user_id, is_admin)
    values (p_circle_id, v_me, true)
    on conflict (circle_id, user_id) do update set is_admin = true;
    return;
  end if;

  -- Public circles: anyone can join
  if v_circle.is_private is not true then
    insert into public.circle_participants (circle_id, user_id, is_admin)
    values (p_circle_id, v_me, false)
    on conflict (circle_id, user_id) do nothing;
    return;
  end if;

  -- Private circle: must have accepted invitation
  select exists(
    select 1 from public.circle_invites
    where circle_id = p_circle_id
      and invitee_id = v_me
      and status = 'accepted'
  ) into v_is_invited;

  if not v_is_invited then
    raise exception using errcode = '42501', message = 'Circle unavailable';
  end if;

  insert into public.circle_participants (circle_id, user_id, is_admin)
  values (p_circle_id, v_me, false)
  on conflict (circle_id, user_id) do nothing;
end $$;

-- 3. Fix leave_circle with admin succession (promote oldest admin, then oldest member)
create or replace function public.leave_circle(p_circle_id uuid)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_circle public.circles;
  v_is_admin boolean;
  v_admin_count int;
  v_new_admin uuid;
begin
  if v_me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;

  select * into v_circle from public.circles where id = p_circle_id;
  if not found then
    raise exception using errcode = '42501', message = 'Circle unavailable';
  end if;

  -- Check if user is a member
  select is_admin into v_is_admin
  from public.circle_participants
  where circle_id = p_circle_id and user_id = v_me;
  if not found then
    return; -- Not a member, nothing to do
  end if;

  -- Creator cannot leave without transferring ownership first
  if v_circle.creator_id = v_me then
    raise exception using errcode = '42501', message = 'Transfer ownership before leaving';
  end if;

  -- Count admins before leaving
  select count(*) into v_admin_count
  from public.circle_participants
  where circle_id = p_circle_id and is_admin = true;

  delete from public.circle_participants
  where circle_id = p_circle_id and user_id = v_me;

  -- If we removed the last admin, promote oldest admin, then oldest member
  if v_is_admin and v_admin_count <= 1 then
    -- Try to promote another admin first
    select user_id into v_new_admin
    from public.circle_participants
    where circle_id = p_circle_id and is_admin = true
    order by joined_at
    limit 1;

    if v_new_admin is not null then
      update public.circle_participants
      set is_admin = true
      where circle_id = p_circle_id and user_id = v_new_admin;
    else
      -- No admins left, promote oldest member
      select user_id into v_new_admin
      from public.circle_participants
      where circle_id = p_circle_id
      order by joined_at
      limit 1;

      if v_new_admin is not null then
        update public.circle_participants
        set is_admin = true
        where circle_id = p_circle_id and user_id = v_new_admin;
      end if;
    end if;
  end if;
end $$;

-- 4. Owner transfer: creator can transfer to another admin
create or replace function public.transfer_circle_ownership(
  p_circle_id uuid,
  p_new_owner_id uuid
)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_circle public.circles;
  v_is_admin boolean;
begin
  if v_me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;

  select * into v_circle from public.circles where id = p_circle_id;
  if not found then
    raise exception using errcode = '42501', message = 'Circle unavailable';
  end if;

  -- Only creator can transfer ownership
  if v_circle.creator_id <> v_me then
    raise exception using errcode = '42501', message = 'Only the creator can transfer ownership';
  end if;

  if p_new_owner_id = v_me then
    raise exception using errcode = '22023', message = 'Already the owner';
  end if;

  -- New owner must be an admin
  select is_admin into v_is_admin
  from public.circle_participants
  where circle_id = p_circle_id and user_id = p_new_owner_id;
  if not found or v_is_admin is not true then
    raise exception using errcode = '42501', message = 'New owner must be an admin';
  end if;

  -- Update creator_id and ensure new owner is admin
  update public.circles set creator_id = p_new_owner_id where id = p_circle_id;
  update public.circle_participants
  set is_admin = true
  where circle_id = p_circle_id and user_id = p_new_owner_id;

  -- Previous creator remains admin
end $$;

-- 5. Admin promotion/demotion (existing admins can promote/demote other members)
create or replace function public.set_circle_member_admin(
  p_circle_id uuid,
  p_user_id uuid,
  p_is_admin boolean
)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_circle public.circles;
  v_is_caller_admin boolean;
  v_target_is_admin boolean;
begin
  if v_me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;

  select * into v_circle from public.circles where id = p_circle_id;
  if not found then
    raise exception using errcode = '42501', message = 'Circle unavailable';
  end if;

  -- Caller must be creator or admin
  if v_circle.creator_id = v_me then
    v_is_caller_admin := true;
  else
    select is_admin into v_is_caller_admin
    from public.circle_participants
    where circle_id = p_circle_id and user_id = v_me;
    if not found or v_is_caller_admin is not true then
      raise exception using errcode = '42501', message = 'Only admins can change admin status';
    end if;
  end if;

  -- Cannot modify creator
  if p_user_id = v_circle.creator_id then
    raise exception using errcode = '42501', message = 'Cannot change creator admin status';
  end if;

  -- Target must be a member
  select is_admin into v_target_is_admin
  from public.circle_participants
  where circle_id = p_circle_id and user_id = p_user_id;
  if not found then
    raise exception using errcode = '42501', message = 'User is not a member';
  end if;

  -- Prevent last admin demotion
  if v_target_is_admin is true and p_is_admin is false then
    if (select count(*) from public.circle_participants where circle_id = p_circle_id and is_admin = true) <= 1 then
      raise exception using errcode = '42501', message = 'Cannot demote last admin';
    end if;
  end if;

  update public.circle_participants
  set is_admin = p_is_admin
  where circle_id = p_circle_id and user_id = p_user_id;
end $$;

-- 6. REVOKE direct client writes on circle_participants (enforce via RPC only)
revoke insert, update, delete on public.circle_participants from public, anon, authenticated;
grant select on public.circle_participants to authenticated;

-- Note: INSERT via join_circle/accept_invite, DELETE via leave_circle/remove_member,
-- UPDATE via set_circle_member_admin are all handled by SECURITY DEFINER functions.
-- This revoke prevents modified clients from bypassing authorization.

-- 7. Circles table: direct UPDATE/DELETE stay allowed but are RLS-scoped to the
--    creator (creator_id = auth.uid() policies below), so they cannot bypass
--    authorization. Creation goes through create_circle (atomic, sets admin).
--    No revoke needed here; the RLS policies are the boundary.
--    (DELETE on circle_participants is revoked above because the old
--    "Users can leave circles" policy let any member self-delete from any
--    circle without the admin-succession checks that leave_circle now does.)

-- 8. REVOKE direct client writes on circle_invites (enforce via RPC only)
revoke insert, update, delete on public.circle_invites from public, anon, authenticated;
grant select on public.circle_invites to authenticated;

-- 9. Grant execute on new functions to authenticated
grant execute on function
  public.create_circle(text, text, boolean, text),
  public.join_circle(uuid),
  public.leave_circle(uuid),
  public.transfer_circle_ownership(uuid, uuid),
  public.set_circle_member_admin(uuid, uuid, boolean)
  to authenticated;