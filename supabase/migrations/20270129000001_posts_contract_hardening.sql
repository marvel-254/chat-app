-- Posts RPC viewer binding, save-upsert compatibility, and scoped grants.
--
-- The RPC signatures remain compatible with the Flutter client. p_viewer is
-- retained for older callers, but it is no longer an identity assertion: a
-- caller can only use their own authenticated id (service_role remains a
-- trusted backend exception). This prevents another user's reaction, save,
-- follow, or hide state from being returned through a spoofed viewer id.

create or replace function public.posts_viewer_is_current(viewer uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select viewer is not null
    and (
      viewer = auth.uid()
      or (auth.uid() is null and current_user = 'service_role')
    );
$$;
revoke all on function public.posts_viewer_is_current(uuid) from public, anon;
grant execute on function public.posts_viewer_is_current(uuid)
  to authenticated, service_role;

-- These helpers are also exposed as RPCs with composite arguments. Keep their
-- signatures for existing RLS policies, but do not let a caller choose another
-- viewer. Security-definer callers retain the same auth.uid() context; trusted
-- service-role/admin calls have no JWT and are the explicit exception.
create or replace function public.posts_visible_to(p public.posts, viewer uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select (viewer = auth.uid()
          or (auth.uid() is null and current_user in ('service_role', 'postgres')))
    and (
      p.user_id = viewer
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
    );
$$;

create or replace function public.post_comment_visible_to(
  c public.post_comment_reactions, viewer uuid
)
returns boolean
language sql
stable
set search_path = ''
as $$
  select (viewer = auth.uid()
          or (auth.uid() is null and current_user in ('service_role', 'postgres')))
    and exists (
      select 1 from public.post_comments pc
      join public.posts p on p.id = pc.post_id
      where pc.id = c.comment_id
        and public.posts_visible_to(p, viewer)
        and not exists (
          select 1 from public.post_hides h
          where h.user_id = viewer and h.post_id = p.id
        )
    );
$$;

-- Remove the pre-upgrade overload if an environment still has it. It did not
-- have the viewer guard and could otherwise remain callable alongside the
-- hardened five-argument function.
drop function if exists public.get_posts_feed(uuid, int, timestamptz, uuid);

create or replace function public.get_posts_feed(
  p_viewer uuid,
  p_limit int default 20,
  p_before timestamptz default null,
  p_for_user uuid default null,
  p_mode text default 'all'
)
returns table (
  id uuid, user_id uuid, caption text, image_description text, media jsonb,
  visibility text, created_at timestamptz, updated_at timestamptz,
  author_username text, author_display_name text, author_avatar_url text,
  reaction_count bigint, my_reaction text, comment_count bigint,
  viewer_has_saved boolean, is_following boolean, is_hidden boolean,
  reaction_breakdown jsonb
)
language sql
stable
set search_path = ''
as $$
  select
    p.id, p.user_id, p.caption, p.image_description, p.media, p.visibility,
    p.created_at, p.updated_at, pr.username, pr.display_name, pr.avatar_url,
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
            where r3.post_id = p.id group by r3.emoji) b
    ), '{}'::jsonb)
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
    and (p_before is null or p.created_at < p_before)
  order by
    case when p_mode = 'for_you' then
      ((select count(*) from public.post_reactions r4 where r4.post_id = p.id) * 2
       + (select count(*) from public.post_comments c2 where c2.post_id = p.id) * 3)
    else 0 end desc,
    p.created_at desc
  limit least(greatest(p_limit, 1), 100)
$$;

create or replace function public.get_post(p_post_id uuid, p_viewer uuid)
returns table (
  id uuid, user_id uuid, caption text, image_description text, media jsonb,
  visibility text, created_at timestamptz, updated_at timestamptz,
  author_username text, author_display_name text, author_avatar_url text,
  reaction_count bigint, my_reaction text, comment_count bigint,
  viewer_has_saved boolean, is_following boolean, is_hidden boolean,
  reaction_breakdown jsonb
)
language sql
stable
set search_path = ''
as $$
  select
    p.id, p.user_id, p.caption, p.image_description, p.media, p.visibility,
    p.created_at, p.updated_at, pr.username, pr.display_name, pr.avatar_url,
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
            where r3.post_id = p.id group by r3.emoji) b
    ), '{}'::jsonb)
  from public.posts p
  left join public.visible_profiles pr on pr.id = p.user_id
  where p.id = p_post_id
    and public.posts_viewer_is_current(p_viewer)
    and public.posts_visible_to(p, p_viewer)
    and not exists (
      select 1 from public.post_hides h
      where h.user_id = p_viewer and h.post_id = p.id
    )
$$;

create or replace function public.get_post_comments(
  p_post_id uuid,
  p_viewer uuid,
  p_limit integer default 30,
  p_before timestamptz default null,
  p_before_id uuid default null
)
returns table (
  id uuid, post_id uuid, user_id uuid, parent_id uuid, content text,
  created_at timestamptz, updated_at timestamptz,
  author_username text, author_display_name text, author_avatar_url text,
  reply_to_user_id uuid, reply_to_username text, reply_to_content text,
  reaction_count bigint, my_reaction text
)
language sql
stable
set search_path = ''
as $$
  select
    c.id, c.post_id, c.user_id, c.parent_id, c.content, c.created_at, c.updated_at,
    pr.username, pr.display_name, pr.avatar_url,
    parent.user_id, parent_pr.username, parent.content,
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
    and public.posts_viewer_is_current(p_viewer)
    and public.posts_visible_to(p, p_viewer)
    and not exists (
      select 1 from public.post_hides h
      where h.user_id = p_viewer and h.post_id = p.id
    )
    and (p_before is null
      or c.created_at > p_before
      or (c.created_at = p_before and (p_before_id is null or c.id > p_before_id)))
  order by c.created_at asc, c.id asc
  limit least(greatest(p_limit, 1), 100)
$$;

create or replace function public.get_saved_posts(
  p_viewer uuid,
  p_limit int default 20,
  p_before timestamptz default null
)
returns table (
  id uuid, user_id uuid, caption text, image_description text, media jsonb,
  visibility text, created_at timestamptz, updated_at timestamptz,
  author_username text, author_display_name text, author_avatar_url text,
  reaction_count bigint, my_reaction text, comment_count bigint,
  viewer_has_saved boolean, saved_at timestamptz
)
language sql
stable
set search_path = ''
as $$
  select
    p.id, p.user_id, p.caption, p.image_description, p.media, p.visibility,
    p.created_at, p.updated_at, pr.username, pr.display_name, pr.avatar_url,
    (select count(*) from public.post_reactions r where r.post_id = p.id)::bigint,
    (select r2.emoji from public.post_reactions r2
      where r2.post_id = p.id and r2.user_id = p_viewer limit 1),
    (select count(*) from public.post_comments c where c.post_id = p.id)::bigint,
    true, s.created_at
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
    and (p_before is null or s.created_at < p_before)
  order by s.created_at desc
  limit least(greatest(p_limit, 1), 100)
$$;

create or replace function public.get_trending_posts(
  p_viewer uuid,
  p_limit int default 6
)
returns table (
  id uuid, user_id uuid, caption text, media jsonb,
  created_at timestamptz, updated_at timestamptz,
  author_username text, author_display_name text, author_avatar_url text,
  reaction_count bigint
)
language sql
stable
set search_path = ''
as $$
  select
    p.id, p.user_id, p.caption, p.media, p.created_at, p.updated_at,
    pr.username, pr.display_name, pr.avatar_url,
    (select count(*) from public.post_reactions r where r.post_id = p.id)::bigint
      as reaction_count
  from public.posts p
  left join public.visible_profiles pr on pr.id = p.user_id
  where public.posts_viewer_is_current(p_viewer)
    and p.visibility = 'everyone'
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

-- The Flutter save operation uses PostgREST merge-duplicates upsert. An UPDATE
-- policy is required for conflict updates; ownership and audience checks keep
-- it limited to the caller's own saves of visible posts.
drop policy if exists "Users update own saves" on public.post_saves;
create policy "Users update own saves"
  on public.post_saves for update to authenticated
using (user_id = auth.uid())
with check (
  user_id = auth.uid()
  and exists (
    select 1 from public.posts p
    where p.id = post_saves.post_id
      and public.posts_visible_to(p, auth.uid())
  )
);

-- Functions default to EXECUTE for PUBLIC in PostgreSQL. Revoke that default
-- explicitly; RLS alone should not be the only boundary for these APIs.
revoke all on function public.get_posts_feed(uuid, int, timestamptz, uuid, text)
  from public, anon;
revoke all on function public.get_post(uuid, uuid) from public, anon;
revoke all on function public.get_post_comments(uuid, uuid, int, timestamptz, uuid)
  from public, anon;
revoke all on function public.get_saved_posts(uuid, int, timestamptz)
  from public, anon;
revoke all on function public.get_trending_posts(uuid, int) from public, anon;
revoke all on function public.set_post_reaction(uuid, text) from public, anon;
revoke all on function public.delete_post_reaction(uuid) from public, anon;
revoke all on function public.set_post_comment_reaction(uuid, text)
  from public, anon;
revoke all on function public.posts_visible_to(public.posts, uuid)
  from public, anon;
revoke all on function public.post_comment_visible_to(
  public.post_comment_reactions, uuid) from public, anon;

grant execute on function public.get_posts_feed(uuid, int, timestamptz, uuid, text)
  to authenticated, service_role;
grant execute on function public.get_post(uuid, uuid)
  to authenticated, service_role;
grant execute on function public.get_post_comments(uuid, uuid, int, timestamptz, uuid)
  to authenticated, service_role;
grant execute on function public.get_saved_posts(uuid, int, timestamptz)
  to authenticated, service_role;
grant execute on function public.get_trending_posts(uuid, int)
  to authenticated, service_role;
grant execute on function public.set_post_reaction(uuid, text)
  to authenticated, service_role;
grant execute on function public.delete_post_reaction(uuid)
  to authenticated, service_role;
grant execute on function public.set_post_comment_reaction(uuid, text)
  to authenticated, service_role;
grant execute on function public.posts_visible_to(public.posts, uuid)
  to authenticated, service_role;
grant execute on function public.post_comment_visible_to(
  public.post_comment_reactions, uuid) to authenticated, service_role;

-- Remove anonymous table access and administrative privileges that PostgREST
-- never needs. Existing DML grants remain for the client workflows.
revoke all on public.posts, public.post_reactions, public.post_comments,
  public.post_comment_reactions, public.post_saves, public.post_hides
  from public, anon;
revoke truncate, trigger, references on public.posts, public.post_reactions,
  public.post_comments, public.post_comment_reactions, public.post_saves,
  public.post_hides from authenticated;

notify pgrst, 'reload schema';
