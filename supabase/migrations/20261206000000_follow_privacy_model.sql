-- #183: Follow-privacy model (private accounts + follow requests)
-- Adds is_private to profiles, creates follow_requests table,
-- and updates RLS/policies to enforce approval flow.

-- 1. Add is_private column to profiles (default false, backfill existing)
alter table public.profiles
  add column if not exists is_private boolean not null default false;

-- Backfill: all existing users are public by default
update public.profiles set is_private = false where is_private is null;

-- 2. Create follow_requests table for private account approval flow
create table if not exists public.follow_requests (
  requester_id uuid not null references auth.users(id) on delete cascade,
  target_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (requester_id, target_id),
  check (requester_id <> target_id)
);

alter table public.follow_requests enable row level security;

-- Requester can read their own pending requests
drop policy if exists "Requester reads own requests" on public.follow_requests;
create policy "Requester reads own requests" on public.follow_requests
  for select to authenticated
  using (requester_id = auth.uid());

-- Target can read requests sent to them
drop policy if exists "Target reads incoming requests" on public.follow_requests;
create policy "Target reads incoming requests" on public.follow_requests
  for select to authenticated
  using (target_id = auth.uid());

-- Requester can insert (send) a request
drop policy if exists "Requester creates request" on public.follow_requests;
create policy "Requester creates request" on public.follow_requests
  for insert to authenticated
  with check (requester_id = auth.uid());

-- Requester can delete (cancel) their own request
drop policy if exists "Requester cancels request" on public.follow_requests;
create policy "Requester cancels request" on public.follow_requests
  for delete to authenticated
  using (requester_id = auth.uid());

-- Target can delete (approve/deny) requests sent to them
drop policy if exists "Target resolves request" on public.follow_requests;
create policy "Target resolves request" on public.follow_requests
  for delete to authenticated
  using (target_id = auth.uid());

-- 3. Update user_follows RLS to only show approved follows (exclude pending)
-- The existing "Users read follow edges" policy already allows reading all follows.
-- We need to ensure that for private accounts, only approved follows are visible
-- through the statuses privacy='followers' policy (handled below).

-- 4. Create helper functions for follow request management

-- Approve a follow request: moves from follow_requests to user_follows
create or replace function public.approve_follow_request(p_target_id uuid, p_requester_id uuid)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or auth.uid() is distinct from p_target_id then
    raise exception using errcode = '42501';
  end if;

  -- Delete the request
  delete from public.follow_requests
  where requester_id = p_requester_id and target_id = p_target_id;

  -- Create the follow edge (upsert in case of race)
  insert into public.user_follows (follower_id, followed_id)
  values (p_requester_id, p_target_id)
  on conflict (follower_id, followed_id) do nothing;
end $$;

revoke all on function public.approve_follow_request(uuid, uuid) from public, anon;
grant execute on function public.approve_follow_request(uuid, uuid) to authenticated;

-- Deny a follow request: just deletes the request
create or replace function public.deny_follow_request(p_target_id uuid, p_requester_id uuid)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or auth.uid() is distinct from p_target_id then
    raise exception using errcode = '42501';
  end if;

  delete from public.follow_requests
  where requester_id = p_requester_id and target_id = p_target_id;
end $$;

revoke all on function public.deny_follow_request(uuid, uuid) from public, anon;
grant execute on function public.deny_follow_request(uuid, uuid) to authenticated;

-- Cancel own follow request
create or replace function public.cancel_follow_request(p_target_id uuid)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception using errcode = '42501'; end if;

  delete from public.follow_requests
  where requester_id = auth.uid() and target_id = p_target_id;
end $$;

revoke all on function public.cancel_follow_request(uuid) from public, anon;
grant execute on function public.cancel_follow_request(uuid) to authenticated;

-- Remove a follower (for public accounts, or approved followers of private accounts)
create or replace function public.remove_follower(p_follower_id uuid)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception using errcode = '42501'; end if;

  delete from public.user_follows
  where follower_id = p_follower_id and followed_id = auth.uid();
end $$;

revoke all on function public.remove_follower(uuid) from public, anon;
grant execute on function public.remove_follower(uuid) to authenticated;

-- 5. Update the statuses "followers" privacy check to only include approved follows
-- (follow_requests are NOT in user_follows, so they're already excluded)
-- The existing policy in 20261104000000_profile_privacy_presence.sql already does:
--   (privacy = 'followers' and exists (select 1 from public.user_follows f where f.follower_id = auth.uid() and f.followed_id = statuses.user_id))
-- This correctly only includes approved follows since follow_requests are a separate table.

-- 6. Add RPC to check if a follow request exists (for UI "Requested" state)
create or replace function public.check_follow_request(p_target_id uuid)
returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  return exists (
    select 1 from public.follow_requests
    where requester_id = auth.uid() and target_id = p_target_id
  );
end $$;

revoke all on function public.check_follow_request(uuid) from public, anon;
grant execute on function public.check_follow_request(uuid) to authenticated;

-- 7. Add RPC to get incoming follow requests (for "Follow requests" screen)
create or replace function public.get_incoming_follow_requests(p_limit integer default 30, p_offset integer default 0)
returns table (
  requester_id uuid,
  username text,
  display_name text,
  avatar_url text,
  created_at timestamptz
)
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then return; end if;

  return query
  select fr.requester_id,
         p.username,
         p.display_name,
         p.avatar_url,
         fr.created_at
  from public.follow_requests fr
  join public.profiles p on p.id = fr.requester_id
  where fr.target_id = auth.uid()
  order by fr.created_at desc
  limit p_limit offset p_offset;
end $$;

revoke all on function public.get_incoming_follow_requests(integer, integer) from public, anon;
grant execute on function public.get_incoming_follow_requests(integer, integer) to authenticated;

-- 8. Add RPC to get outgoing follow requests (for "Requested" state)
create or replace function public.get_outgoing_follow_requests(p_limit integer default 30, p_offset integer default 0)
returns table (
  target_id uuid,
  username text,
  display_name text,
  avatar_url text,
  created_at timestamptz
)
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then return; end if;

  return query
  select fr.target_id,
         p.username,
         p.display_name,
         p.avatar_url,
         fr.created_at
  from public.follow_requests fr
  join public.profiles p on p.id = fr.target_id
  where fr.requester_id = auth.uid()
  order by fr.created_at desc
  limit p_limit offset p_offset;
end $$;

revoke all on function public.get_outgoing_follow_requests(integer, integer) from public, anon;
grant execute on function public.get_outgoing_follow_requests(integer, integer) to authenticated;
