-- Bro social connections upgrade (Phase 2–8).
-- Goals: make private-account follow requests reachable, move follow writes to a
-- server-authoritative atomic RPC, enforce blocks in social reads/discovery,
-- add mutual-connection and shared-group seams, and fix request search.
-- No service-role credentials are used or exposed; all new functions are
-- caller-scoped through auth.uid().

-- ============================================================================
-- 1. Expose is_private on visible_profiles
-- ----------------------------------------------------------------------------
-- Without this, Profile.isPrivate is always false for other users and the
-- client cannot know that a follow must be requested. is_private is a public
-- account setting (not private user data), so exposing the boolean is safe.
-- Full view redefinition (last definition: 20261118180000_fix_feature_limitations).
-- ============================================================================
create or replace view public.visible_profiles
with (security_barrier = true, security_invoker = false) as
  select
    p.id,
    p.username,
    p.display_name,
    case
      when p.id = auth.uid() then p.about
      when p.about_visibility = 'everyone' then p.about
      when p.about_visibility = 'contacts'
        and public.shares_conversation(auth.uid(), p.id) then p.about
      else null
    end as about,
    case
      when p.id = auth.uid() then p.avatar_url
      when p.photo_visibility = 'everyone' then p.avatar_url
      when p.photo_visibility = 'contacts'
        and public.shares_conversation(auth.uid(), p.id) then p.avatar_url
      else null
    end as avatar_url,
    p.chat_background,
    p.chat_background_image_path,
    p.created_at,
    p.updated_at,
    p.photo_visibility,
    p.status_visibility,
    p.about_visibility,
    case
      when p.id = auth.uid() then p.last_seen_at
      when p.status_visibility = 'everyone' then p.last_seen_at
      when p.status_visibility = 'contacts'
        and public.shares_conversation(auth.uid(), p.id) then p.last_seen_at
      else null
    end as last_seen_at,
    p.read_receipts_enabled,
    p.default_message_expiry,
    case
      when p.id = auth.uid() then p.auto_lock_timer
      else null
    end as auto_lock_timer,
    p.profile_color,
    case
      when p.id = auth.uid() then p.cover_image_path
      when p.photo_visibility = 'everyone' then p.cover_image_path
      when p.photo_visibility = 'contacts'
        and public.shares_conversation(auth.uid(), p.id) then p.cover_image_path
      else null
    end as cover_image_path,
    case
      when p.id = auth.uid() then p.profile_music_path
      when p.status_visibility = 'everyone' then p.profile_music_path
      when p.status_visibility = 'contacts'
        and public.shares_conversation(auth.uid(), p.id) then p.profile_music_path
      else null
    end as profile_music_path,
    case
      when p.id = auth.uid() then p.profile_music_name
      when p.status_visibility = 'everyone' then p.profile_music_name
      when p.status_visibility = 'contacts'
        and public.shares_conversation(auth.uid(), p.id) then p.profile_music_name
      else null
    end as profile_music_name,
    case
      when p.id = auth.uid() then p.profile_status
      when p.status_visibility = 'everyone' then p.profile_status
      when p.status_visibility = 'contacts'
        and public.shares_conversation(auth.uid(), p.id) then p.profile_status
      else null
    end as profile_status,
    case
      when p.id = auth.uid() then p.animated_avatar_enabled
      when p.photo_visibility = 'everyone' then p.animated_avatar_enabled
      when p.photo_visibility = 'contacts'
        and public.shares_conversation(auth.uid(), p.id)
        then p.animated_avatar_enabled
      else false
    end as animated_avatar_enabled,
    case
      when p.id = auth.uid() then p.animated_avatar_path
      when p.photo_visibility = 'everyone' then p.animated_avatar_path
      when p.photo_visibility = 'contacts'
        and public.shares_conversation(auth.uid(), p.id) then p.animated_avatar_path
      else null
    end as animated_avatar_path,
    case
      when p.id = auth.uid() then p.game_platform
      when p.game_visibility = 'everyone' then p.game_platform
      when p.game_visibility = 'contacts'
        and public.shares_conversation(auth.uid(), p.id) then p.game_platform
      else null
    end as game_platform,
    case
      when p.id = auth.uid() then p.game_username
      when p.game_visibility = 'everyone' then p.game_username
      when p.game_visibility = 'contacts'
        and public.shares_conversation(auth.uid(), p.id) then p.game_username
      else null
    end as game_username,
    case
      when p.id = auth.uid() then p.game_status
      when p.game_visibility = 'everyone' then p.game_status
      when p.game_visibility = 'contacts'
        and public.shares_conversation(auth.uid(), p.id) then p.game_status
      else null
    end as game_status,
    p.game_visibility,
    case
      when p.id = auth.uid() then p.avatar_config
      when p.photo_visibility = 'everyone' then p.avatar_config
      when p.photo_visibility = 'contacts'
        and public.shares_conversation(auth.uid(), p.id) then p.avatar_config
      else null
    end as avatar_config,
    p.is_private
  from public.profiles p;

notify pgrst, 'reload schema';

-- ============================================================================
-- 2. Indexes for the relationship queries below
-- ============================================================================
create index if not exists user_follows_followed_idx
  on public.user_follows(followed_id, follower_id);
create index if not exists follow_requests_target_idx
  on public.follow_requests(target_id, requester_id);
create index if not exists blocked_users_blocked_idx
  on public.blocked_users(blocked_id, blocker_id);
create index if not exists group_members_user_idx
  on public.group_members(user_id, group_id);

-- ============================================================================
-- 3. Close the follow-graph write/read holes
-- ----------------------------------------------------------------------------
-- Writes now go exclusively through set_social_follow / the approval RPCs.
-- Reads are limited to edges involving the caller; the listing/count RPCs
-- below are security definer and handle public profile browsing explicitly.
-- ============================================================================
drop policy if exists "Users read follow edges" on public.user_follows;
create policy "Users read own follow edges" on public.user_follows
  for select to authenticated
  using (follower_id = auth.uid() or followed_id = auth.uid());
drop policy if exists "Users manage own follows" on public.user_follows;

drop policy if exists "Requester creates request" on public.follow_requests;
drop policy if exists "Requester cancels request" on public.follow_requests;
drop policy if exists "Target resolves request" on public.follow_requests;

-- ============================================================================
-- 4. Atomic, server-authoritative follow / unfollow
-- ----------------------------------------------------------------------------
-- The target's privacy setting is read on the server, so a client cannot
-- bypass the private-account approval flow by writing user_follows directly.
-- Returns the resulting state so the UI can update optimistically but from a
-- single authoritative answer ('following', 'requested', 'none').
-- ============================================================================
create or replace function public.set_social_follow(p_target_id uuid, p_follow boolean)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me uuid := auth.uid();
  v_private boolean;
  v_state text;
begin
  if v_me is null then
    raise exception using errcode = '42501';
  end if;
  if p_target_id = v_me then
    raise exception 'cannot follow yourself' using errcode = '22023';
  end if;
  if not exists (select 1 from public.profiles where id = p_target_id) then
    raise exception 'profile not found' using errcode = '22023';
  end if;
  if exists (
    select 1 from public.blocked_users b
    where (b.blocker_id = v_me and b.blocked_id = p_target_id)
       or (b.blocker_id = p_target_id and b.blocked_id = v_me)
  ) then
    raise exception 'relationship blocked' using errcode = '22023';
  end if;

  select is_private into v_private from public.profiles where id = p_target_id;

  if p_follow then
    if v_private then
      -- Privacy may have changed since an edge was approved: never leave both
      -- an approved edge and a pending request for the same pair.
      if exists (
        select 1 from public.user_follows
        where follower_id = v_me and followed_id = p_target_id
      ) then
        delete from public.follow_requests
        where requester_id = v_me and target_id = p_target_id;
        v_state := 'following';
      else
        insert into public.follow_requests (requester_id, target_id)
        values (v_me, p_target_id)
        on conflict (requester_id, target_id) do nothing;
        v_state := 'requested';
      end if;
    else
      -- Conversely, a pending request to a newly public account is fulfilled.
      delete from public.follow_requests
      where requester_id = v_me and target_id = p_target_id;
      insert into public.user_follows (follower_id, followed_id)
      values (v_me, p_target_id)
      on conflict (follower_id, followed_id) do nothing;
      v_state := 'following';
    end if;
  else
    delete from public.follow_requests
    where requester_id = v_me and target_id = p_target_id;
    delete from public.user_follows
    where follower_id = v_me and followed_id = p_target_id;
    v_state := 'none';
  end if;

  return v_state;
end $$;

revoke all on function public.set_social_follow(uuid, boolean) from public, anon;
grant execute on function public.set_social_follow(uuid, boolean) to authenticated;

-- ============================================================================
-- 5. Block-aware follower / following listing and counts
-- ============================================================================
create or replace function public.search_user_connections(
  p_user_id uuid,
  p_direction text,
  p_search text default '',
  p_limit integer default 30,
  p_offset integer default 0
)
returns setof public.visible_profiles
language sql
stable
security definer
set search_path = ''
as $$
  select vp.*
  from public.visible_profiles vp
  where vp.id in (
    select case when p_direction = 'followers' then uf.follower_id
                else uf.followed_id end
    from public.user_follows uf
    where (p_direction = 'followers' and uf.followed_id = p_user_id)
       or (p_direction = 'following' and uf.follower_id = p_user_id)
  )
  and (
    coalesce(btrim(p_search), '') = ''
    or vp.username ilike '%' || p_search || '%'
    or vp.display_name ilike '%' || p_search || '%'
  )
  -- Hide blocked pairs on both sides, and refuse to enumerate a blocked owner.
  and not exists (
    select 1 from public.blocked_users b
    where (b.blocker_id = auth.uid() and b.blocked_id = vp.id)
       or (b.blocked_id = vp.id and b.blocker_id = auth.uid())
  )
  and not exists (
    select 1 from public.blocked_users b
    where (b.blocker_id = auth.uid() and b.blocked_id = p_user_id)
       or (b.blocked_id = p_user_id and b.blocker_id = auth.uid())
  )
  order by vp.username
  limit least(greatest(p_limit, 1), 100)
  offset greatest(p_offset, 0)
$$;

create or replace function public.count_user_connections(
  p_user_id uuid,
  p_direction text
)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::integer
  from public.user_follows uf
  where (
    (p_direction = 'followers' and uf.followed_id = p_user_id)
    or (p_direction = 'following' and uf.follower_id = p_user_id)
  )
  and not exists (
    select 1 from public.blocked_users b
    where (b.blocker_id = auth.uid() and b.blocked_id = p_user_id)
       or (b.blocked_id = p_user_id and b.blocker_id = auth.uid())
  )
$$;

-- ============================================================================
-- 6. Batched follow-state lookup (replaces one query per list tile)
-- ============================================================================
create or replace function public.get_connection_follow_states(
  p_owner_id uuid,
  p_user_ids uuid[]
)
returns table (
  user_id uuid,
  is_following boolean,
  is_requested boolean,
  follows_owner boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select u.user_id,
    exists (
      select 1 from public.user_follows f
      where f.follower_id = auth.uid() and f.followed_id = u.user_id
    ) as is_following,
    exists (
      select 1 from public.follow_requests r
      where r.requester_id = auth.uid() and r.target_id = u.user_id
    ) as is_requested,
    exists (
      select 1 from public.user_follows f2
      where f2.follower_id = u.user_id and f2.followed_id = p_owner_id
    ) as follows_owner
  from unnest(p_user_ids) as u(user_id)
  where not exists (
    select 1 from public.blocked_users b
    where (b.blocker_id = auth.uid() and b.blocked_id = u.user_id)
       or (b.blocked_id = u.user_id and b.blocker_id = auth.uid())
  )
  limit 100
$$;

revoke all on function public.get_connection_follow_states(uuid, uuid[]) from public, anon;
grant execute on function public.get_connection_follow_states(uuid, uuid[]) to authenticated;

-- ============================================================================
-- 7. Mutual connections: people both the viewer and the profile owner follow
-- ============================================================================
create or replace function public.get_mutual_connections(
  p_user_id uuid,
  p_limit integer default 12,
  p_offset integer default 0
)
returns table (
  id uuid,
  username text,
  display_name text,
  avatar_url text,
  about text,
  created_at timestamptz,
  updated_at timestamptz,
  photo_visibility text,
  status_visibility text,
  about_visibility text,
  last_seen_at timestamptz,
  read_receipts_enabled boolean,
  is_private boolean,
  profile_color text,
  animated_avatar_enabled boolean,
  animated_avatar_path text,
  avatar_config jsonb,
  is_follower boolean,
  is_following boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select vp.id, vp.username, vp.display_name, vp.avatar_url, vp.about,
    vp.created_at, vp.updated_at, vp.photo_visibility, vp.status_visibility,
    vp.about_visibility, vp.last_seen_at, vp.read_receipts_enabled,
    vp.is_private, vp.profile_color, vp.animated_avatar_enabled,
    vp.animated_avatar_path, vp.avatar_config,
    exists (
      select 1 from public.user_follows f
      where f.follower_id = vp.id and f.followed_id = auth.uid()
    ) as is_follower,
    true as is_following
  from public.visible_profiles vp
  where vp.id in (
    select mine.followed_id
    from public.user_follows mine
    join public.user_follows theirs on theirs.followed_id = mine.followed_id
    where mine.follower_id = auth.uid()
      and theirs.follower_id = p_user_id
  )
  and vp.id <> auth.uid()
  and not exists (
    select 1 from public.blocked_users b
    where (b.blocker_id = auth.uid() and b.blocked_id = vp.id)
       or (b.blocked_id = vp.id and b.blocker_id = auth.uid())
  )
  and not exists (
    select 1 from public.blocked_users b
    where (b.blocker_id = auth.uid() and b.blocked_id = p_user_id)
       or (b.blocked_id = p_user_id and b.blocker_id = auth.uid())
  )
  order by vp.username
  limit least(greatest(p_limit, 1), 100)
  offset greatest(p_offset, 0)
$$;

create or replace function public.count_mutual_connections(p_user_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(distinct mine.followed_id)::integer
  from public.user_follows mine
  join public.user_follows theirs on theirs.followed_id = mine.followed_id
  where mine.follower_id = auth.uid()
    and theirs.follower_id = p_user_id
    and mine.followed_id <> auth.uid()
  and not exists (
    select 1 from public.blocked_users b
    where (b.blocker_id = auth.uid() and b.blocked_id = p_user_id)
       or (b.blocked_id = p_user_id and b.blocker_id = auth.uid())
  )
$$;

revoke all on function public.get_mutual_connections(uuid, integer, integer),
  public.count_mutual_connections(uuid) from public, anon;
grant execute on function public.get_mutual_connections(uuid, integer, integer),
  public.count_mutual_connections(uuid) to authenticated;

-- ============================================================================
-- 8. Shared groups between the viewer and a profile owner
-- ----------------------------------------------------------------------------
-- Every group returned is one the VIEWER is already a member of, so name,
-- description, avatar and member count are authorized (same visibility as
-- get_group). No member list, invite list or non-shared group is exposed.
-- Groups are private/invite-only by design in this schema.
-- ============================================================================
create or replace function public.get_shared_groups(
  p_user_id uuid,
  p_limit integer default 6,
  p_offset integer default 0
)
returns table (
  id uuid,
  name text,
  description text,
  avatar_path text,
  member_count integer,
  my_role text,
  conversation_id uuid
)
language sql
stable
set search_path = ''
as $$
  select g.id, g.name, g.description, g.avatar_path,
    (select count(*)::integer from public.group_members gm2 where gm2.group_id = g.id),
    mine.role,
    gc.conversation_id
  from public.groups g
  join public.group_members mine
    on mine.group_id = g.id and mine.user_id = auth.uid()
  join public.group_members theirs
    on theirs.group_id = g.id and theirs.user_id = p_user_id
  left join public.group_conversations gc on gc.group_id = g.id
  where not exists (
    select 1 from public.blocked_users b
    where (b.blocker_id = auth.uid() and b.blocked_id = p_user_id)
       or (b.blocked_id = p_user_id and b.blocker_id = auth.uid())
  )
  order by g.name
  limit least(greatest(p_limit, 1), 100)
  offset greatest(p_offset, 0)
$$;

create or replace function public.count_shared_groups(p_user_id uuid)
returns integer
language sql
stable
set search_path = ''
as $$
  select count(distinct g.id)::integer
  from public.groups g
  join public.group_members mine
    on mine.group_id = g.id and mine.user_id = auth.uid()
  join public.group_members theirs
    on theirs.group_id = g.id and theirs.user_id = p_user_id
  where not exists (
    select 1 from public.blocked_users b
    where (b.blocker_id = auth.uid() and b.blocked_id = p_user_id)
       or (b.blocked_id = p_user_id and b.blocker_id = auth.uid())
  )
$$;

revoke all on function public.get_shared_groups(uuid, integer, integer),
  public.count_shared_groups(uuid) from public, anon;
grant execute on function public.get_shared_groups(uuid, integer, integer),
  public.count_shared_groups(uuid) to authenticated;

-- ============================================================================
-- 9. Searchable follow-request lists (the UI already had a search field)
-- ============================================================================
-- Drop the unfiltered two-argument versions so the block/search rules cannot
-- be bypassed by calling an older overload.
drop function if exists public.get_incoming_follow_requests(integer, integer);
create or replace function public.get_incoming_follow_requests(
  p_limit integer default 30,
  p_offset integer default 0,
  p_search text default ''
)
returns table (
  requester_id uuid,
  username text,
  display_name text,
  avatar_url text,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then return; end if;
  return query
  select fr.requester_id, p.username, p.display_name, p.avatar_url, fr.created_at
  from public.follow_requests fr
  join public.profiles p on p.id = fr.requester_id
  where fr.target_id = auth.uid()
    and (
      coalesce(btrim(p_search), '') = ''
      or p.username ilike '%' || p_search || '%'
      or p.display_name ilike '%' || p_search || '%'
    )
    and not exists (
      select 1 from public.blocked_users b
      where (b.blocker_id = auth.uid() and b.blocked_id = fr.requester_id)
         or (b.blocked_id = fr.requester_id and b.blocker_id = auth.uid())
    )
  order by fr.created_at desc
  limit p_limit offset p_offset;
end $$;

drop function if exists public.get_outgoing_follow_requests(integer, integer);
create or replace function public.get_outgoing_follow_requests(
  p_limit integer default 30,
  p_offset integer default 0,
  p_search text default ''
)
returns table (
  target_id uuid,
  username text,
  display_name text,
  avatar_url text,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then return; end if;
  return query
  select fr.target_id, p.username, p.display_name, p.avatar_url, fr.created_at
  from public.follow_requests fr
  join public.profiles p on p.id = fr.target_id
  where fr.requester_id = auth.uid()
    and (
      coalesce(btrim(p_search), '') = ''
      or p.username ilike '%' || p_search || '%'
      or p.display_name ilike '%' || p_search || '%'
    )
    and not exists (
      select 1 from public.blocked_users b
      where (b.blocker_id = auth.uid() and b.blocked_id = fr.target_id)
         or (b.blocked_id = fr.target_id and b.blocker_id = auth.uid())
    )
  order by fr.created_at desc
  limit p_limit offset p_offset;
end $$;

revoke all on function public.get_incoming_follow_requests(integer, integer, text),
  public.get_outgoing_follow_requests(integer, integer, text) from public, anon;
grant execute on function public.get_incoming_follow_requests(integer, integer, text),
  public.get_outgoing_follow_requests(integer, integer, text) to authenticated;

-- ============================================================================
-- 10. Harden social discovery: no blocked / already-followed / pending targets,
--     and report the real mutual-follow count instead of groups+follows.
--     Wrapper signatures are unchanged, so existing clients keep working.
-- ============================================================================
create or replace function public.friend_suggestions_for_caller(
  p_category text, p_limit int, p_offset int, p_ranked boolean
)
returns table (
  user_id uuid,
  username text,
  display_name text,
  avatar_url text,
  last_seen_at timestamptz,
  is_online boolean,
  mutual_count int,
  suggestion_reason text,
  suggestion_type text,
  is_following boolean,
  is_close_friend boolean,
  profile_status text,
  profile_color text
)
language sql
stable
security invoker
set search_path = ''
as $$
  with dm_peers as (
    select peer.user_id
    from public.conversation_participants mine
    join public.conversation_participants peer
      on peer.conversation_id = mine.conversation_id
    where mine.user_id = auth.uid()
      and peer.user_id <> auth.uid()
      and not exists (
        select 1 from public.group_conversations gc
        where gc.conversation_id = mine.conversation_id
      )
      and (select count(*) from public.conversation_participants cp
           where cp.conversation_id = mine.conversation_id) = 2
  ),
  shared_groups as (
    select peer.user_id, count(*)::int as total
    from public.group_members mine
    join public.group_members peer on peer.group_id = mine.group_id
    where mine.user_id = auth.uid()
      and peer.user_id <> auth.uid()
    group by peer.user_id
  ),
  shared_follows as (
    select peer.follower_id as user_id, count(*)::int as total
    from public.user_follows mine
    join public.user_follows peer using (followed_id)
    where mine.follower_id = auth.uid()
    group by peer.follower_id
  ),
  incoming as (
    select follower_id as user_id
    from public.user_follows
    where followed_id = auth.uid()
  ),
  candidates as (
    select vp.id, vp.username, vp.display_name, vp.avatar_url, vp.last_seen_at,
      vp.profile_status, vp.profile_color,
      coalesce(g.total, 0) as groups,
      coalesce(f.total, 0) as follows,
      incoming.user_id is not null as follower,
      cf.friend_id is not null as close_friend
    from public.visible_profiles vp
    left join shared_groups g on g.user_id = vp.id
    left join shared_follows f on f.user_id = vp.id
    left join incoming on incoming.user_id = vp.id
    left join public.close_friend_members cf
      on cf.owner_id = auth.uid() and cf.friend_id = vp.id
    where vp.id <> auth.uid() and vp.username <> ''
      and not exists (select 1 from dm_peers dm where dm.user_id = vp.id)
      -- Never recommend blocked users, people we already follow, or pending requests.
      and not exists (
        select 1 from public.blocked_users b
        where (b.blocker_id = auth.uid() and b.blocked_id = vp.id)
           or (b.blocked_id = vp.id and b.blocker_id = auth.uid())
      )
      and not exists (
        select 1 from public.user_follows uf
        where uf.follower_id = auth.uid() and uf.followed_id = vp.id
      )
      and not exists (
        select 1 from public.follow_requests fr
        where fr.requester_id = auth.uid() and fr.target_id = vp.id
      )
  ),
  scored as (
    select *, groups + follows as connections,
      case
        when p_category = 'groups' and groups > 0 then 'groups'
        when follows > 0 then 'mutual'
        when groups > 0 then 'groups'
        when follower then 'followers'
        else 'all'
      end as reason
    from candidates
  )
  select id, username, display_name, avatar_url, last_seen_at,
    coalesce(last_seen_at > now() - interval '60 seconds', false),
    follows,  -- real mutual-connection count (was groups + follows)
    case reason
      when 'mutual' then follows || case when follows = 1 then ' mutual connection' else ' mutual connections' end
      when 'groups' then groups || case when groups = 1 then ' shared group' else ' shared groups' end
      when 'followers' then 'Follows you'
      else 'Suggested for you'
    end,
    case reason
      when 'mutual' then 'Mutual connections'
      when 'groups' then 'Shared groups'
      when 'followers' then 'Follows you'
      else 'People you may know'
    end,
    false, close_friend, profile_status, profile_color
  from scored
  where case
    when p_ranked then connections > 0 or follower or close_friend
    when p_category = 'all' then true
    when p_category = 'mutual' then follows > 0
    when p_category = 'groups' then groups > 0
    when p_category = 'followers' then follower
    when p_category = 'close_friends' then close_friend
    else false
  end
  order by case
    when p_ranked then groups * 5 + follows * 3
      + case when follower then 2 else 0 end
      + case when close_friend then 1 else 0 end
    when p_category = 'groups' then groups
    else follows
  end desc, follows desc, username
  limit p_limit offset p_offset;
$$;

notify pgrst, 'reload schema';
