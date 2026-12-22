-- ============================================================
-- BRO Posts — upgrade: moderation, threaded discussions, safe
-- optimistic interactions, notifications and scalable feed RPCs.
--
-- Additive and reversible where possible. Does not alter the
-- existing posts/post_reactions/post_comments/post_saves columns
-- required by the shipped MVP.
-- ============================================================

-- -----------------------------------------------------------------
-- 1. Shared audience predicate: block-aware + pinned search_path.
--    Replaces the previous definition in-place; all existing RLS
--    policies (posts, storage, reactions, comments, saves) call it.
-- -----------------------------------------------------------------
create or replace function public.posts_visible_to(p public.posts, viewer uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select p.user_id = viewer
    or (
      not exists (
        select 1 from public.blocked_users b
        where (b.blocker_id = viewer and b.blocked_id = p.user_id)
           or (b.blocker_id = p.user_id and b.blocked_id = viewer)
      )
      and (
        p.visibility = 'everyone'
        or (p.visibility = 'followers' and exists (
          select 1 from public.user_follows f
          where f.follower_id = viewer and f.followed_id = p.user_id
        ))
        or (p.visibility = 'close_friends' and exists (
          select 1 from public.close_friend_members c
          where c.owner_id = p.user_id and c.friend_id = viewer
        ))
      )
    )
$$;

-- -----------------------------------------------------------------
-- 2. Hide-for-me (viewer-local, private)
-- -----------------------------------------------------------------
create table if not exists public.post_hides (
  user_id uuid not null references auth.users(id) on delete cascade,
  post_id uuid not null references public.posts(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, post_id)
);
create index if not exists post_hides_user_idx
  on public.post_hides (user_id, created_at desc);
alter table public.post_hides enable row level security;

drop policy if exists "Users manage own post hides" on public.post_hides;
create policy "Users manage own post hides"
  on public.post_hides for all to authenticated
  using (user_id = (select auth.uid()))
  with check (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.posts p
      where p.id = post_hides.post_id
        and public.posts_visible_to(p, auth.uid())
    )
  );

-- Hiding a post must also stop serving its private media to the hider.
drop policy if exists "Viewers read post media" on storage.objects;
create policy "Viewers read post media"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'post-media'
    and exists (
      select 1 from public.posts p, jsonb_array_elements(p.media) m
      where m->>'path' = storage.objects.name
        and public.posts_visible_to(p, auth.uid())
        and (storage.foldername(storage.objects.name))[1] = p.user_id::text
        and not exists (
          select 1 from public.post_hides h
          where h.user_id = auth.uid() and h.post_id = p.id
        )
    )
  );

-- Hide-for-me also removes reaction rows from the hider's view.
drop policy if exists "Reactions readable" on public.post_reactions;
create policy "Reactions readable"
  on public.post_reactions for select to authenticated
  using (exists (
    select 1 from public.posts p
    where p.id = post_reactions.post_id
      and public.posts_visible_to(p, auth.uid())
      and not exists (
        select 1 from public.post_hides h
        where h.user_id = auth.uid() and h.post_id = p.id
      )
  ));

-- -----------------------------------------------------------------
-- 3. Comment editing + comment reactions
-- -----------------------------------------------------------------
alter table public.post_comments
  add column if not exists updated_at timestamptz not null default now();
create index if not exists post_comments_user_created_idx
  on public.post_comments (user_id, created_at desc);

-- Guard identity columns on comment updates; only content may change.
create or replace function public.guard_post_comment_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.id is distinct from old.id
     or new.post_id is distinct from old.post_id
     or new.user_id is distinct from old.user_id
     or new.parent_id is distinct from old.parent_id
     or new.created_at is distinct from old.created_at then
    raise exception 'comment identity cannot be changed'
      using errcode = 'check_violation';
  end if;
  if new.content is distinct from old.content then
    new.updated_at := now();
  end if;
  return new;
end;
$$;

drop trigger if exists guard_post_comment_update_trg on public.post_comments;
create trigger guard_post_comment_update_trg
  before update on public.post_comments
  for each row execute function public.guard_post_comment_update();

drop policy if exists "Comment author edits own comment" on public.post_comments;
create policy "Comment author edits own comment"
  on public.post_comments for update to authenticated
  using (user_id = (select auth.uid()))
  with check (
    user_id = (select auth.uid())
    and char_length(content) between 1 and 1000
  );

create table if not exists public.post_comment_reactions (
  comment_id uuid not null references public.post_comments(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  emoji text not null check (
    emoji in ('❤️', '😂', '🔥', '😮', '😢', '👏')
  ),
  created_at timestamptz not null default now(),
  primary key (comment_id, user_id)
);
create index if not exists post_comment_reactions_comment_idx
  on public.post_comment_reactions (comment_id);
create index if not exists post_comment_reactions_user_created_idx
  on public.post_comment_reactions (user_id, created_at desc);
alter table public.post_comment_reactions enable row level security;

create or replace function public.post_comment_visible_to(
  c public.post_comment_reactions, viewer uuid
)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (
    select 1 from public.post_comments pc
    join public.posts p on p.id = pc.post_id
    where pc.id = c.comment_id
      and public.posts_visible_to(p, viewer)
      and not exists (
        select 1 from public.post_hides h
        where h.user_id = viewer and h.post_id = p.id
      )
  )
$$;

drop policy if exists "Comment reactions readable" on public.post_comment_reactions;
create policy "Comment reactions readable"
  on public.post_comment_reactions for select to authenticated
  using (public.post_comment_visible_to(post_comment_reactions, auth.uid()));

-- Writes go through set_post_comment_reaction (SECURITY DEFINER) so a viewer
-- can react to any visible comment with one atomic upsert/delete.
create or replace function public.set_post_comment_reaction(
  p_comment_id uuid,
  p_emoji text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_post_id uuid;
  v_recent int;
begin
  if me is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;
  select count(*) into v_recent
    from public.post_comment_reactions
   where user_id = me and created_at > now() - interval '1 minute';
  if v_recent >= 60 then
    raise exception 'Too many reactions. Please wait a moment.'
      using errcode = '42501';
  end if;

  select p.id into v_post_id
    from public.post_comments c
    join public.posts p on p.id = c.post_id
   where c.id = p_comment_id
     and public.posts_visible_to(p, me)
     and not exists (
       select 1 from public.post_hides h
       where h.user_id = me and h.post_id = p.id
     );
  if v_post_id is null then
    raise exception 'cannot react to this comment' using errcode = '42501';
  end if;

  if p_emoji is null or p_emoji = '' then
    delete from public.post_comment_reactions
     where comment_id = p_comment_id and user_id = me;
    return null;
  end if;
  if p_emoji not in ('❤️', '😂', '🔥', '😮', '😢', '👏') then
    raise exception 'invalid reaction' using errcode = '22023';
  end if;

  insert into public.post_comment_reactions (comment_id, user_id, emoji)
  values (p_comment_id, me, p_emoji)
  on conflict (comment_id, user_id) do update set emoji = excluded.emoji;
  return p_emoji;
end;
$$;
revoke all on function public.set_post_comment_reaction(uuid, text)
  from public, anon;
grant execute on function public.set_post_comment_reaction(uuid, text)
  to authenticated;

-- -----------------------------------------------------------------
-- 4. Pin search_path + rate-limit the existing reaction RPCs
-- -----------------------------------------------------------------
create or replace function public.set_post_reaction(
  p_post_id uuid,
  p_emoji text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_old text;
  v_recent int;
begin
  if me is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;
  select count(*) into v_recent
    from public.post_reactions
   where user_id = me and created_at > now() - interval '1 minute';
  if v_recent >= 60 then
    raise exception 'Too many reactions. Please wait a moment.'
      using errcode = '42501';
  end if;

  if p_emoji is null or p_emoji = '' then
    delete from public.post_reactions where post_id = p_post_id and user_id = me;
    return null;
  end if;
  if not exists (
    select 1 from public.posts p
    where p.id = p_post_id and public.posts_visible_to(p, me)
      and not exists (
        select 1 from public.post_hides h
        where h.user_id = me and h.post_id = p.id
      )
  ) then
    raise exception 'cannot react to this post' using errcode = '42501';
  end if;
  if p_emoji not in ('❤️', '😂', '🔥', '😮', '😢', '👏') then
    raise exception 'invalid reaction' using errcode = '22023';
  end if;

  select emoji into v_old from public.post_reactions
   where post_id = p_post_id and user_id = me;
  if v_old is distinct from p_emoji then
    insert into public.post_reactions (post_id, user_id, emoji)
    values (p_post_id, me, p_emoji)
    on conflict (post_id, user_id) do update set emoji = excluded.emoji;
  end if;
  return p_emoji;
end;
$$;

create or replace function public.delete_post_reaction(p_post_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.post_reactions
   where post_id = p_post_id and user_id = auth.uid();
end;
$$;

-- -----------------------------------------------------------------
-- 5. Spam-sensitive insert rate limits (DB-enforced, not client-only)
-- -----------------------------------------------------------------
create or replace function public.posts_insert_rate_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_min int;
  v_hour int;
begin
  if me is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;
  select count(*) into v_min from public.posts
   where user_id = me and created_at > now() - interval '1 minute';
  select count(*) into v_hour from public.posts
   where user_id = me and created_at > now() - interval '1 hour';
  if v_min >= 6 or v_hour >= 30 then
    raise exception 'You are posting too quickly. Please wait a moment.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

drop trigger if exists posts_insert_rate_limit_trg on public.posts;
create trigger posts_insert_rate_limit_trg
  before insert on public.posts
  for each row execute function public.posts_insert_rate_limit();

create or replace function public.post_comments_insert_rate_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_min int;
  v_hour int;
begin
  if me is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;
  select count(*) into v_min from public.post_comments
   where user_id = me and created_at > now() - interval '1 minute';
  select count(*) into v_hour from public.post_comments
   where user_id = me and created_at > now() - interval '1 hour';
  if v_min >= 15 or v_hour >= 100 then
    raise exception 'You are commenting too quickly. Please wait a moment.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

drop trigger if exists post_comments_insert_rate_limit_trg on public.post_comments;
create trigger post_comments_insert_rate_limit_trg
  before insert on public.post_comments
  for each row execute function public.post_comments_insert_rate_limit();

create index if not exists post_reactions_user_created_idx
  on public.post_reactions (user_id, created_at desc);

-- -----------------------------------------------------------------
-- 6. Optimised feed / detail / saved / discovery RPCs
--    Scalar subqueries replace the O(reactions * comments) join
--    multiplication in the MVP. Adds is_following, is_hidden and
--    reaction_breakdown for client-side UI without N+1 calls.
-- -----------------------------------------------------------------
-- Single 5-arg signature (p_mode defaults to 'all' for backwards-compatible
-- PostgREST calls with 2-4 named args). Drop the 4-arg version first: two
-- overloads with defaulted trailing args make partial SQL calls ambiguous.
drop function if exists public.get_posts_feed(uuid, int, timestamptz, uuid);
create function public.get_posts_feed(
  p_viewer uuid,
  p_limit int default 20,
  p_before timestamptz default null,
  p_for_user uuid default null,
  p_mode text default 'all'
)
returns table (
  id uuid,
  user_id uuid,
  caption text,
  image_description text,
  media jsonb,
  visibility text,
  created_at timestamptz,
  updated_at timestamptz,
  author_username text,
  author_display_name text,
  author_avatar_url text,
  reaction_count bigint,
  my_reaction text,
  comment_count bigint,
  viewer_has_saved boolean,
  is_following boolean,
  is_hidden boolean,
  reaction_breakdown jsonb
)
language sql
stable
set search_path = ''
as $$
  select
    p.id,
    p.user_id,
    p.caption,
    p.image_description,
    p.media,
    p.visibility,
    p.created_at,
    p.updated_at,
    pr.username,
    pr.display_name,
    pr.avatar_url,
    (select count(*) from public.post_reactions r where r.post_id = p.id)::bigint,
    (select r2.emoji from public.post_reactions r2
      where r2.post_id = p.id and r2.user_id = p_viewer limit 1),
    (select count(*) from public.post_comments c where c.post_id = p.id)::bigint,
    exists (select 1 from public.post_saves s
             where s.post_id = p.id and s.user_id = p_viewer),
    exists (select 1 from public.user_follows f
             where f.follower_id = p_viewer and f.followed_id = p.user_id),
    exists (select 1 from public.post_hides h
             where h.user_id = p_viewer and h.post_id = p.id),
    coalesce((
      select jsonb_object_agg(b.emoji, b.cnt)
        from (select r3.emoji, count(*) as cnt
                from public.post_reactions r3
               where r3.post_id = p.id
               group by r3.emoji) b
    ), '{}'::jsonb)
  from public.posts p
  left join public.visible_profiles pr on pr.id = p.user_id
  where public.posts_visible_to(p, p_viewer)
    and not exists (
      select 1 from public.post_hides h
      where h.user_id = p_viewer and h.post_id = p.id
    )
    and (p_for_user is null or p.user_id = p_for_user)
    and (p_mode is distinct from 'following' or exists (
      select 1 from public.user_follows f2
      where f2.follower_id = p_viewer and f2.followed_id = p.user_id
    ))
    and (p_before is null or p.created_at < p_before)
  order by
    case when p_mode = 'for_you' then
      ((select count(*) from public.post_reactions r4 where r4.post_id = p.id) * 2
       + (select count(*) from public.post_comments c2 where c2.post_id = p.id) * 3)
    else 0 end desc,
    p.created_at desc
  limit least(greatest(p_limit, 1), 100)
$$;

drop function if exists public.get_post(uuid, uuid);
create function public.get_post(p_post_id uuid, p_viewer uuid)
returns table (
  id uuid,
  user_id uuid,
  caption text,
  image_description text,
  media jsonb,
  visibility text,
  created_at timestamptz,
  updated_at timestamptz,
  author_username text,
  author_display_name text,
  author_avatar_url text,
  reaction_count bigint,
  my_reaction text,
  comment_count bigint,
  viewer_has_saved boolean,
  is_following boolean,
  is_hidden boolean,
  reaction_breakdown jsonb
)
language sql
stable
set search_path = ''
as $$
  select
    p.id,
    p.user_id,
    p.caption,
    p.image_description,
    p.media,
    p.visibility,
    p.created_at,
    p.updated_at,
    pr.username,
    pr.display_name,
    pr.avatar_url,
    (select count(*) from public.post_reactions r where r.post_id = p.id)::bigint,
    (select r2.emoji from public.post_reactions r2
      where r2.post_id = p.id and r2.user_id = p_viewer limit 1),
    (select count(*) from public.post_comments c where c.post_id = p.id)::bigint,
    exists (select 1 from public.post_saves s
             where s.post_id = p.id and s.user_id = p_viewer),
    exists (select 1 from public.user_follows f
             where f.follower_id = p_viewer and f.followed_id = p.user_id),
    exists (select 1 from public.post_hides h
             where h.user_id = p_viewer and h.post_id = p.id),
    coalesce((
      select jsonb_object_agg(b.emoji, b.cnt)
        from (select r3.emoji, count(*) as cnt
                from public.post_reactions r3
               where r3.post_id = p.id
               group by r3.emoji) b
    ), '{}'::jsonb)
  from public.posts p
  left join public.visible_profiles pr on pr.id = p.user_id
  where p.id = p_post_id
    and public.posts_visible_to(p, p_viewer)
    and not exists (
      select 1 from public.post_hides h
      where h.user_id = p_viewer and h.post_id = p.id
    )
$$;

-- Cursor-paginated, author+reply-context enriched comments for a single post.
-- Keyset cursor (created_at, id) avoids gaps/duplicates on equal timestamps.
create or replace function public.get_post_comments(
  p_post_id uuid,
  p_viewer uuid,
  p_limit int default 30,
  p_before timestamptz default null,
  p_before_id uuid default null
)
returns table (
  id uuid,
  post_id uuid,
  user_id uuid,
  parent_id uuid,
  content text,
  created_at timestamptz,
  updated_at timestamptz,
  author_username text,
  author_display_name text,
  author_avatar_url text,
  reply_to_user_id uuid,
  reply_to_username text,
  reply_to_content text,
  reaction_count bigint,
  my_reaction text
)
language sql
stable
set search_path = ''
as $$
  select
    c.id,
    c.post_id,
    c.user_id,
    c.parent_id,
    c.content,
    c.created_at,
    c.updated_at,
    pr.username,
    pr.display_name,
    pr.avatar_url,
    parent.user_id,
    parent_pr.username,
    parent.content,
    (select count(*) from public.post_comment_reactions cr
      where cr.comment_id = c.id)::bigint,
    (select cr2.emoji from public.post_comment_reactions cr2
      where cr2.comment_id = c.id and cr2.user_id = p_viewer limit 1)
  from public.post_comments c
  join public.posts p on p.id = c.post_id
  left join public.visible_profiles pr on pr.id = c.user_id
  left join public.post_comments parent on parent.id = c.parent_id
  left join public.visible_profiles parent_pr on parent_pr.id = parent.user_id
  where c.post_id = p_post_id
    and public.posts_visible_to(p, p_viewer)
    and not exists (
      select 1 from public.post_hides h
      where h.user_id = p_viewer and h.post_id = p.id
    )
    and (p_before is null
      or c.created_at < p_before
      or (c.created_at = p_before and (p_before_id is null or c.id < p_before_id)))
  order by c.created_at asc, c.id asc
  limit least(greatest(p_limit, 1), 100)
$$;

create or replace function public.get_saved_posts(
  p_viewer uuid,
  p_limit int default 20,
  p_before timestamptz default null
)
returns table (
  id uuid,
  user_id uuid,
  caption text,
  image_description text,
  media jsonb,
  visibility text,
  created_at timestamptz,
  updated_at timestamptz,
  author_username text,
  author_display_name text,
  author_avatar_url text,
  reaction_count bigint,
  my_reaction text,
  comment_count bigint,
  viewer_has_saved boolean,
  saved_at timestamptz
)
language sql
stable
set search_path = ''
as $$
  select
    p.id,
    p.user_id,
    p.caption,
    p.image_description,
    p.media,
    p.visibility,
    p.created_at,
    p.updated_at,
    pr.username,
    pr.display_name,
    pr.avatar_url,
    (select count(*) from public.post_reactions r where r.post_id = p.id)::bigint,
    (select r2.emoji from public.post_reactions r2
      where r2.post_id = p.id and r2.user_id = p_viewer limit 1),
    (select count(*) from public.post_comments c where c.post_id = p.id)::bigint,
    true,
    s.created_at
  from public.post_saves s
  join public.posts p on p.id = s.post_id
  left join public.visible_profiles pr on pr.id = p.user_id
  where s.user_id = p_viewer
    and public.posts_visible_to(p, p_viewer)
    and not exists (
      select 1 from public.post_hides h
      where h.user_id = p_viewer and h.post_id = p.id
    )
    and (p_before is null or s.created_at < p_before)
  order by s.created_at desc
  limit least(greatest(p_limit, 1), 100)
$$;

create or replace function public.get_trending_posts(
  p_viewer uuid,
  p_limit int default 6
)
returns table (
  id uuid,
  user_id uuid,
  caption text,
  media jsonb,
  created_at timestamptz,
  updated_at timestamptz,
  author_username text,
  author_display_name text,
  author_avatar_url text,
  reaction_count bigint
)
language sql
stable
set search_path = ''
as $$
  select
    p.id,
    p.user_id,
    p.caption,
    p.media,
    p.created_at,
    p.updated_at,
    pr.username,
    pr.display_name,
    pr.avatar_url,
    (select count(*) from public.post_reactions r where r.post_id = p.id)::bigint as reaction_count
  from public.posts p
  left join public.visible_profiles pr on pr.id = p.user_id
  where p.visibility = 'everyone'
    and p.user_id <> p_viewer
    and p.created_at > now() - interval '7 days'
    and public.posts_visible_to(p, p_viewer)
    and not exists (
      select 1 from public.post_hides h
      where h.user_id = p_viewer and h.post_id = p.id
    )
  order by reaction_count desc, p.created_at desc
  limit least(greatest(p_limit, 1), 50)
$$;

grant execute on function public.get_posts_feed(uuid, int, timestamptz, uuid, text) to authenticated;
grant execute on function public.get_post(uuid, uuid) to authenticated;
grant execute on function public.get_post_comments(uuid, uuid, int, timestamptz, uuid) to authenticated;
grant execute on function public.get_saved_posts(uuid, int, timestamptz) to authenticated;
grant execute on function public.get_trending_posts(uuid, int) to authenticated;

-- -----------------------------------------------------------------
-- 7. Social notification events for post owners (uses existing
--    bro_notification_events; no message content stored).
-- -----------------------------------------------------------------
create or replace function public.notify_post_owner_on_comment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner uuid;
  v_parent_author uuid;
begin
  if auth.uid() is null then return new; end if;
  select p.user_id into v_owner
    from public.posts p where p.id = new.post_id;
  if v_owner is not null and v_owner <> auth.uid()
     and not exists (
       select 1 from public.blocked_users b
       where (b.blocker_id = v_owner and b.blocked_id = auth.uid())
          or (b.blocker_id = auth.uid() and b.blocked_id = v_owner)
     ) then
    insert into public.bro_notification_events
      (user_id, category, kind, source_id, actor_id, group_key)
    values
      (v_owner, 'social', 'post_comment', new.post_id, auth.uid(),
       'post_comment:' || new.post_id::text);
  end if;

  -- Reply author also gets a targeted notification (unless it is the post
  -- owner who already received one above, or is blocked).
  if new.parent_id is not null then
    select c.user_id into v_parent_author
      from public.post_comments c where c.id = new.parent_id;
    if v_parent_author is not null and v_parent_author <> auth.uid()
       and (v_parent_author is distinct from v_owner)
       and not exists (
         select 1 from public.blocked_users b
         where (b.blocker_id = v_parent_author and b.blocked_id = auth.uid())
            or (b.blocker_id = auth.uid() and b.blocked_id = v_parent_author)
       ) then
      insert into public.bro_notification_events
        (user_id, category, kind, source_id, actor_id, group_key)
      values
        (v_parent_author, 'social', 'post_reply', new.post_id, auth.uid(),
         'post_reply:' || new.post_id::text);
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists notify_post_owner_on_comment_trg on public.post_comments;
create trigger notify_post_owner_on_comment_trg
  after insert on public.post_comments
  for each row execute function public.notify_post_owner_on_comment();

create or replace function public.notify_post_owner_on_reaction()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner uuid;
begin
  if auth.uid() is null then return new; end if;
  select p.user_id into v_owner
    from public.posts p where p.id = new.post_id;
  if v_owner is null or v_owner = auth.uid() then return new; end if;
  if exists (
    select 1 from public.blocked_users b
    where (b.blocker_id = v_owner and b.blocked_id = auth.uid())
       or (b.blocker_id = auth.uid() and b.blocked_id = v_owner)
  ) then return new; end if;
  insert into public.bro_notification_events
    (user_id, category, kind, source_id, actor_id, group_key)
  values
    (v_owner, 'social', 'post_reaction', new.post_id, auth.uid(),
     'post_reaction:' || new.post_id::text || ':' || date_trunc('hour', now())::text);
  return new;
end;
$$;

drop trigger if exists notify_post_owner_on_reaction_trg on public.post_reactions;
create trigger notify_post_owner_on_reaction_trg
  after insert on public.post_reactions
  for each row execute function public.notify_post_owner_on_reaction();

-- post_reactions is not subscribed to globally by the client; keep
-- post_comments targeted realtime only to limit fan-out.
do $$
begin
  if exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'post_reactions'
  ) then
    alter publication supabase_realtime drop table public.post_reactions;
  end if;
end;
$$;
