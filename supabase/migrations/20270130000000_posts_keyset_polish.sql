-- Composite keyset cursors for post feeds and saved posts.
--
-- The original RPCs remain in place for older clients. New clients use these
-- additive page functions so a page boundary cannot skip rows when timestamps
-- tie (or when For You orders by engagement rather than creation time).

create or replace function public.get_posts_feed_page(
  p_viewer uuid,
  p_limit int default 20,
  p_before timestamptz default null,
  p_for_user uuid default null,
  p_mode text default 'all',
  p_before_score bigint default null,
  p_before_id uuid default null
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
  with feed_rows as (
    select
      p.id,
      p.user_id,
      p.caption,
      p.image_description,
      p.media,
      p.visibility,
      p.created_at,
      p.updated_at,
      pr.username as author_username,
      pr.display_name as author_display_name,
      pr.avatar_url as author_avatar_url,
      (select count(*) from public.post_reactions r
        where r.post_id = p.id)::bigint as reaction_count,
      (select r2.emoji from public.post_reactions r2
        where r2.post_id = p.id and r2.user_id = p_viewer limit 1) as my_reaction,
      (select count(*) from public.post_comments c
        where c.post_id = p.id)::bigint as comment_count,
      exists (select 1 from public.post_saves s
        where s.post_id = p.id and s.user_id = p_viewer) as viewer_has_saved,
      exists (select 1 from public.user_follows f
        where f.follower_id = p_viewer and f.followed_id = p.user_id) as is_following,
      exists (select 1 from public.post_hides h
        where h.user_id = p_viewer and h.post_id = p.id) as is_hidden,
      coalesce((
        select jsonb_object_agg(b.emoji, b.cnt)
        from (select r3.emoji, count(*) as cnt
              from public.post_reactions r3
              where r3.post_id = p.id group by r3.emoji) b
      ), '{}'::jsonb) as reaction_breakdown
    from public.posts p
    left join public.visible_profiles pr on pr.id = p.user_id
    where public.posts_viewer_is_current(p_viewer)
      and public.posts_visible_to(p, p_viewer)
      and not exists (
        select 1 from public.post_hides h
        where h.user_id = p_viewer and h.post_id = p.id
      )
      and (p_for_user is null or p.user_id = p_for_user)
      and (p_mode is distinct from 'following' or exists (
        select 1 from public.user_follows f2
        where f2.follower_id = p_viewer and f2.followed_id = p.user_id
      ))
  ),
  scored_rows as (
    select
      feed_rows.*,
      case when p_mode = 'for_you' then
        reaction_count * 2 + comment_count * 3
      else 0 end as feed_score
    from feed_rows
  ),
  page_rows as (
    select *
    from scored_rows
    where p_before is null
      -- Compatibility for callers using the old date-only cursor.
      or (p_before_id is null and created_at < p_before)
      -- New clients provide the complete cursor, including engagement score.
      or (p_before_id is not null and (
        feed_score < coalesce(p_before_score, 0)
        or (feed_score = coalesce(p_before_score, 0) and created_at < p_before)
        or (feed_score = coalesce(p_before_score, 0)
            and created_at = p_before and id < p_before_id)
      ))
    order by feed_score desc, created_at desc, id desc
    limit least(greatest(p_limit, 1), 100)
  )
  select
    id, user_id, caption, image_description, media, visibility,
    created_at, updated_at, author_username, author_display_name,
    author_avatar_url, reaction_count, my_reaction, comment_count,
    viewer_has_saved, is_following, is_hidden, reaction_breakdown
  from page_rows
  order by feed_score desc, created_at desc, id desc
$$;

create or replace function public.get_saved_posts_page(
  p_viewer uuid,
  p_limit int default 20,
  p_before timestamptz default null,
  p_before_id uuid default null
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
  reaction_breakdown jsonb,
  saved_at timestamptz
)
language sql
stable
set search_path = ''
as $$
  with saved_rows as (
    select
      p.id,
      p.user_id,
      p.caption,
      p.image_description,
      p.media,
      p.visibility,
      p.created_at,
      p.updated_at,
      pr.username as author_username,
      pr.display_name as author_display_name,
      pr.avatar_url as author_avatar_url,
      (select count(*) from public.post_reactions r
        where r.post_id = p.id)::bigint as reaction_count,
      (select r2.emoji from public.post_reactions r2
        where r2.post_id = p.id and r2.user_id = p_viewer limit 1) as my_reaction,
      (select count(*) from public.post_comments c
        where c.post_id = p.id)::bigint as comment_count,
      true as viewer_has_saved,
      exists (select 1 from public.user_follows f
        where f.follower_id = p_viewer and f.followed_id = p.user_id)
        as is_following,
      exists (select 1 from public.post_hides h
        where h.user_id = p_viewer and h.post_id = p.id) as is_hidden,
      coalesce((
        select jsonb_object_agg(b.emoji, b.cnt)
        from (select r3.emoji, count(*) as cnt
              from public.post_reactions r3
              where r3.post_id = p.id group by r3.emoji) b
      ), '{}'::jsonb) as reaction_breakdown,
      s.created_at as saved_at
    from public.post_saves s
    join public.posts p on p.id = s.post_id
    left join public.visible_profiles pr on pr.id = p.user_id
    where public.posts_viewer_is_current(p_viewer)
      and s.user_id = p_viewer
      and public.posts_visible_to(p, p_viewer)
      and not exists (
        select 1 from public.post_hides h
        where h.user_id = p_viewer and h.post_id = p.id
      )
  ),
  page_rows as (
    select *
    from saved_rows
    where p_before is null
      or (p_before_id is null and saved_at < p_before)
      or (p_before_id is not null and (
        saved_at < p_before
        or (saved_at = p_before and id < p_before_id)
      ))
    order by saved_at desc, id desc
    limit least(greatest(p_limit, 1), 100)
  )
  select
    id, user_id, caption, image_description, media, visibility,
    created_at, updated_at, author_username, author_display_name,
    author_avatar_url, reaction_count, my_reaction, comment_count,
    viewer_has_saved, is_following, is_hidden, reaction_breakdown, saved_at
  from page_rows
  order by saved_at desc, id desc
$$;

-- Support deterministic tie-breaking without changing the existing indexes.
create index if not exists posts_created_at_id_idx
  on public.posts (created_at desc, id desc);
create index if not exists post_saves_user_created_post_idx
  on public.post_saves (user_id, created_at desc, post_id desc);

revoke all on function public.get_posts_feed_page(
  uuid, int, timestamptz, uuid, text, bigint, uuid
) from public, anon;
revoke all on function public.get_saved_posts_page(
  uuid, int, timestamptz, uuid
) from public, anon;

grant execute on function public.get_posts_feed_page(
  uuid, int, timestamptz, uuid, text, bigint, uuid
) to authenticated, service_role;
grant execute on function public.get_saved_posts_page(
  uuid, int, timestamptz, uuid
) to authenticated, service_role;

notify pgrst, 'reload schema';
