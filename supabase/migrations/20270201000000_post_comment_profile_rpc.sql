-- Post comment/reaction reads must not rely on PostgREST embedding
-- visible_profiles. post_comments.user_id and post_reactions.user_id reference
-- auth.users, so those embeds do not have a declared relationship to the
-- profiles-backed view. Keep the existing visibility predicates and return the
-- author fields explicitly instead.
--
-- The write RPCs also accept a client operation id. A retry of the same
-- operation returns the original row instead of inserting a duplicate when the
-- first response was lost after the insert committed.

create or replace function public.get_post_comment(
  p_comment_id uuid,
  p_viewer uuid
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
  author_avatar_config jsonb,
  reply_to_user_id uuid,
  reply_to_username text,
  reply_to_content text,
  reaction_count bigint,
  my_reaction text
)
language sql
stable
security invoker
set search_path = ''
as $$
  select
    c.id, c.post_id, c.user_id, c.parent_id, c.content,
    c.created_at, c.updated_at,
    pr.username, pr.display_name, pr.avatar_url, pr.avatar_config,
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
  where c.id = p_comment_id
    and public.posts_viewer_is_current(p_viewer)
    and public.posts_visible_to(p, p_viewer)
    and not exists (
      select 1 from public.post_hides h
      where h.user_id = p_viewer and h.post_id = p.id
    )
$$;

create or replace function public.add_post_comment(
  p_post_id uuid,
  p_content text,
  p_parent_id uuid default null,
  p_client_id uuid default null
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
  author_avatar_config jsonb,
  reply_to_user_id uuid,
  reply_to_username text,
  reply_to_content text,
  reaction_count bigint,
  my_reaction text
)
language plpgsql
security invoker
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_id uuid := coalesce(p_client_id, gen_random_uuid());
  v_content text := btrim(p_content);
  v_existing public.post_comments%rowtype;
begin
  if me is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;
  if v_content is null or char_length(v_content) < 1 or
     char_length(v_content) > 1000 then
    raise exception 'Comments must be between 1 and 1000 characters.'
      using errcode = '22023';
  end if;
  if not exists (
    select 1 from public.posts p
    where p.id = p_post_id
      and public.posts_visible_to(p, me)
      and not exists (
        select 1 from public.post_hides h
        where h.user_id = me and h.post_id = p.id
      )
  ) then
    raise exception 'cannot comment on this post' using errcode = '42501';
  end if;
  if p_parent_id is not null and not exists (
    select 1 from public.post_comments parent
    where parent.id = p_parent_id and parent.post_id = p_post_id
  ) then
    raise exception 'parent comment not found' using errcode = '22023';
  end if;

  -- Fast path for a retry whose original response was lost.
  select * into v_existing from public.post_comments c where c.id = v_id;
  if found then
    if v_existing.user_id is distinct from me or
       v_existing.post_id is distinct from p_post_id or
       v_existing.parent_id is distinct from p_parent_id or
       v_existing.content is distinct from v_content then
      raise exception 'comment operation id was already used'
        using errcode = '23505';
    end if;
    return query select * from public.get_post_comment(v_id, me);
    return;
  end if;

  -- The conflict clause also closes the race between two retries with the same
  -- operation id. Validation below rejects an id owned by another operation.
  insert into public.post_comments (id, post_id, user_id, parent_id, content)
  values (v_id, p_post_id, me, p_parent_id, v_content)
  on conflict do nothing;

  select * into v_existing from public.post_comments c where c.id = v_id;
  if not found then
    raise exception 'comment could not be created' using errcode = '42501';
  end if;
  if v_existing.user_id is distinct from me or
     v_existing.post_id is distinct from p_post_id or
     v_existing.parent_id is distinct from p_parent_id or
     v_existing.content is distinct from v_content then
    raise exception 'comment operation id was already used'
      using errcode = '23505';
  end if;

  return query select * from public.get_post_comment(v_id, me);
end;
$$;

create or replace function public.update_post_comment(
  p_comment_id uuid,
  p_content text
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
  author_avatar_config jsonb,
  reply_to_user_id uuid,
  reply_to_username text,
  reply_to_content text,
  reaction_count bigint,
  my_reaction text
)
language plpgsql
security invoker
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_content text := btrim(p_content);
  v_existing public.post_comments%rowtype;
begin
  if me is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;
  if v_content is null or char_length(v_content) < 1 or
     char_length(v_content) > 1000 then
    raise exception 'Comments must be between 1 and 1000 characters.'
      using errcode = '22023';
  end if;

  select * into v_existing from public.post_comments c
  where c.id = p_comment_id and c.user_id = me;
  if not found then
    raise exception 'comment not found' using errcode = '42501';
  end if;

  update public.post_comments c
     set content = v_content
   where c.id = p_comment_id and c.user_id = me;

  return query select * from public.get_post_comment(p_comment_id, me);
end;
$$;

create or replace function public.get_post_reactions(
  p_post_id uuid,
  p_viewer uuid
)
returns table (
  post_id uuid,
  user_id uuid,
  emoji text,
  created_at timestamptz,
  username text,
  display_name text,
  avatar_url text,
  avatar_config jsonb
)
language sql
stable
security invoker
set search_path = ''
as $$
  select
    r.post_id, r.user_id, r.emoji, r.created_at,
    pr.username, pr.display_name, pr.avatar_url, pr.avatar_config
  from public.post_reactions r
  join public.posts p on p.id = r.post_id
  left join public.visible_profiles pr on pr.id = r.user_id
  where r.post_id = p_post_id
    and public.posts_viewer_is_current(p_viewer)
    and public.posts_visible_to(p, p_viewer)
    and not exists (
      select 1 from public.post_hides h
      where h.user_id = p_viewer and h.post_id = p.id
    )
  order by r.created_at, r.user_id
$$;

revoke all on function public.get_post_comment(uuid, uuid) from public, anon;
revoke all on function public.add_post_comment(uuid, text, uuid, uuid)
  from public, anon;
revoke all on function public.update_post_comment(uuid, text)
  from public, anon;
revoke all on function public.get_post_reactions(uuid, uuid) from public, anon;

grant execute on function public.get_post_comment(uuid, uuid)
  to authenticated, service_role;
grant execute on function public.add_post_comment(uuid, text, uuid, uuid)
  to authenticated, service_role;
grant execute on function public.update_post_comment(uuid, text)
  to authenticated, service_role;
grant execute on function public.get_post_reactions(uuid, uuid)
  to authenticated, service_role;

notify pgrst, 'reload schema';
