-- ============================================================
-- BRO Posts — image-first social posts with animated reactions
-- ============================================================

-- -----------------------------------------------------------------
-- Private storage bucket for post media. Objects: <uid>/<uuid>.<ext>.
-- Reads are granted to signed URLs via RLS below (mirrors status-media).
-- -----------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('post-media', 'post-media', false, 10485760,
   array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- Owner can upload their own post media (path: <uid>/<uuid>.<ext>)
create policy "Posts upload own media"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'post-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

create policy "Posts update own media"
  on storage.objects for update to authenticated
  using (
    bucket_id = 'post-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  )
  with check (
    bucket_id = 'post-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

create policy "Posts delete own media"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'post-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

-- -----------------------------------------------------------------
-- posts
-- -----------------------------------------------------------------
create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  caption text,
  image_description text,
  media jsonb not null default '[]'::jsonb
    check (jsonb_typeof(media) = 'array' and jsonb_array_length(media) >= 1),
  visibility text not null default 'everyone'
    check (visibility in ('everyone', 'followers', 'close_friends', 'only_me')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint posts_caption_length check (caption is null or char_length(caption) <= 2200),
  constraint posts_image_description_length check (
    image_description is null or char_length(image_description) <= 2000
  ),
  -- Media must be private-bucket object keys (relative paths), never remote
  -- URLs: the private bucket + owner-bound read policy is the whole trust
  -- model, so a remote URL would bypass it and leak the viewer's connection.
  -- Remote-URL rejection for posts.media is enforced by the
  -- posts_media_no_remote_urls trigger below: PostgreSQL disallows subqueries
  -- in CHECK constraints, so the guard is a row trigger, not a table check.
);

create index if not exists posts_created_at_idx on public.posts (created_at desc);
create index if not exists posts_user_created_idx
  on public.posts (user_id, created_at desc);

-- Reject remote URLs in posts.media: post media must be private-bucket object
-- keys (relative paths), never absolute URLs. PostgreSQL forbids subqueries in
-- CHECK constraints, so this is enforced by a row trigger.
create or replace function public.posts_media_no_remote_urls()
returns trigger
language plpgsql
as $$
begin
  if new.media is not null
     and jsonb_typeof(new.media) = 'array'
     and exists (
       select 1 from jsonb_array_elements(new.media) m
       where (m->>'path') ~ '^(https?:)?//'
          or (m->>'path') ~ '^[a-zA-Z][a-zA-Z0-9+.-]*:'
     )
  then
    raise exception 'post media must be private-bucket object keys (no remote URLs)'
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

create trigger posts_media_no_remote_urls_trg
  before insert or update of media on public.posts
  for each row execute function public.posts_media_no_remote_urls();

-- Audience predicate shared by all post tables and storage RLS.
create or replace function public.posts_visible_to(p public.posts, viewer uuid)
returns boolean
language sql
stable
as $$
  select
    p.user_id = viewer
    or (p.visibility = 'everyone')
    or (p.visibility = 'followers' and exists (
      select 1 from public.user_follows f
      where f.follower_id = viewer and f.followed_id = p.user_id
    ))
    or (p.visibility = 'close_friends' and exists (
      select 1 from public.close_friend_members c
      where c.owner_id = p.user_id and c.friend_id = viewer
    ))
$$;

-- Viewers may read media only while it backs a post they can see AND the
-- object is owned by the post author (path folder == post user_id). Kept
-- AFTER public.posts + posts_visible_to are created: policies on storage.objects
-- that reference a table/function must be defined once those objects exist, or
-- migration apply fails with "relation does not exist".
create policy "Viewers read post media"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'post-media'
    and exists (
      select 1 from public.posts p, jsonb_array_elements(p.media) m
      where m->>'path' = storage.objects.name
        and public.posts_visible_to(p, auth.uid())
        and (storage.foldername(storage.objects.name))[1] = p.user_id::text
    )
  );

-- Feed fetch: returns posts the viewer may see with author + aggregates in
-- one round trip (no N+1 profile or reaction-count queries).
alter table public.posts enable row level security;

create policy "Posts visible"
  on public.posts for select to authenticated
  using (public.posts_visible_to(posts, auth.uid()));

create policy "Users create own posts"
  on public.posts for insert to authenticated
  with check (user_id = auth.uid());

create policy "Users update own posts"
  on public.posts for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

create policy "Users delete own posts"
  on public.posts for delete to authenticated
  using (user_id = auth.uid());

-- -----------------------------------------------------------------
-- post_reactions — one reaction per user per post
-- -----------------------------------------------------------------
create table if not exists public.post_reactions (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  emoji text not null check (
    emoji in ('❤️', '😂', '🔥', '😮', '😢', '👏')
  ),
  created_at timestamptz not null default now(),
  unique (post_id, user_id)
);

create index if not exists post_reactions_post_idx on public.post_reactions (post_id);
create index if not exists post_reactions_user_idx on public.post_reactions (user_id);

alter table public.post_reactions enable row level security;

-- Reaction flow is executed by the RPC below under one transaction, so the
-- per-table policies only need to gate direct accidental writes politely.
create policy "Reactions readable"
  on public.post_reactions for select to authenticated
  using (exists (
    select 1 from public.posts p
    where p.id = post_reactions.post_id
      and public.posts_visible_to(p, auth.uid())
  ));

-- React endpoint (upsert/change/remove) — optimistic + idempotent.
create or replace function public.set_post_reaction(
  p_post_id uuid,
  p_emoji text
)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  me uuid := auth.uid();
  v_old text;
begin
  if me is null then
    raise exception 'not authenticated';
  end if;
  if p_emoji is null or p_emoji = '' then
    delete from public.post_reactions where post_id = p_post_id and user_id = me;
    return null;
  end if;
  if not exists (
    select 1 from public.posts p
    where p.id = p_post_id and public.posts_visible_to(p, me)
  ) then
    raise exception 'cannot react to this post';
  end if;
  if p_emoji not in ('❤️', '😂', '🔥', '😮', '😢', '👏') then
    raise exception 'invalid reaction';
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

-- Convenience remove (used by UI "remove reaction").
create or replace function public.delete_post_reaction(p_post_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.post_reactions where post_id = p_post_id and user_id = auth.uid();
end;
$$;

grant execute on function public.set_post_reaction(uuid, text) to authenticated;
grant execute on function public.delete_post_reaction(uuid) to authenticated;

-- -----------------------------------------------------------------
-- post_comments (flat + optional reply-to)
-- -----------------------------------------------------------------
create table if not exists public.post_comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  -- Parent must live in the SAME post: composite FK to (id, post_id) below
  -- guarantees deleting one post's comment can never cascade a reply from
  -- another post.
  parent_id uuid,
  content text not null check (char_length(content) between 1 and 1000),
  created_at timestamptz not null default now(),
  unique (id, post_id),
  foreign key (parent_id, post_id)
    references public.post_comments (id, post_id) on delete cascade
);

create index if not exists post_comments_post_created_idx
  on public.post_comments (post_id, created_at asc);
create index if not exists post_comments_user_idx on public.post_comments (user_id);

alter table public.post_comments enable row level security;

create policy "Comments readable"
  on public.post_comments for select to authenticated
  using (exists (
    select 1 from public.posts p
    where p.id = post_comments.post_id
      and public.posts_visible_to(p, auth.uid())
  ));

create policy "Users create comments on visible posts"
  on public.post_comments for insert to authenticated
  with check (
    user_id = auth.uid()
    and exists (
      select 1 from public.posts p
      where p.id = post_comments.post_id
        and public.posts_visible_to(p, auth.uid())
    )
  );

-- A user may delete their own comment, OR moderate (delete any comment on)
-- a post they authored. The same-post composite FK above keeps deletion
-- scoped to the post, so a post owner cannot cascade into another post's
-- threads.
create policy "Comment author deletes own comment"
  on public.post_comments for delete to authenticated
  using (
    user_id = auth.uid()
    or exists (
      select 1 from public.posts p
      where p.id = post_comments.post_id
        and p.user_id = auth.uid()
    )
  );

-- -----------------------------------------------------------------
-- post_saves (bookmarks)
-- -----------------------------------------------------------------
create table if not exists public.post_saves (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (post_id, user_id)
);

create index if not exists post_saves_user_idx on public.post_saves (user_id, created_at desc);
create index if not exists post_saves_post_idx on public.post_saves (post_id);

alter table public.post_saves enable row level security;

create policy "Saves visible to owner"
  on public.post_saves for select to authenticated
  using (user_id = auth.uid());

create policy "Users save visible posts"
  on public.post_saves for insert to authenticated
  with check (
    user_id = auth.uid()
    and exists (
      select 1 from public.posts p
      where p.id = post_saves.post_id
        and public.posts_visible_to(p, auth.uid())
    )
  );

create policy "Users remove own saves"
  on public.post_saves for delete to authenticated
  using (user_id = auth.uid());

-- Saved posts feed (own bookmarks) with author + counts.
create or replace function public.get_posts_feed(
  p_viewer uuid,
  p_limit int default 20,
  p_before timestamptz default null,
  p_for_user uuid default null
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
  viewer_has_saved boolean
)
language sql
stable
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
    count(distinct r.id) as reaction_count,
    (select r2.emoji from public.post_reactions r2
      where r2.post_id = p.id and r2.user_id = p_viewer limit 1) as my_reaction,
    count(distinct c.id) as comment_count,
    (exists (
      select 1 from public.post_saves s
      where s.post_id = p.id and s.user_id = p_viewer
    )) as viewer_has_saved
  from public.posts p
  left join public.post_reactions r on r.post_id = p.id
  left join public.post_comments c on c.post_id = p.id
  left join public.visible_profiles pr on pr.id = p.user_id
  where public.posts_visible_to(p, p_viewer)
    and (p_for_user is null or p.user_id = p_for_user)
    and (p_before is null or p.created_at < p_before)
  group by p.id, pr.username, pr.display_name, pr.avatar_url
  order by p.created_at desc
  limit least(greatest(p_limit, 1), 100)
$$;

-- Single post fetch with the same aggregates (detail view, deep link).
create or replace function public.get_post(p_post_id uuid, p_viewer uuid)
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
  viewer_has_saved boolean
)
language sql
stable
as $$
  -- Resolve the EXACT requested post under the audience policy. We do NOT go
  -- through get_posts_feed's limit-1 "author newest" shortcut, which could
  -- return an empty result when p_post_id isn't the author's newest visible
  -- post (a false 'Post not found').
  select p.id,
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
         (select count(*) from public.post_reactions r
           where r.post_id = p.id)::bigint as reaction_count,
         (select r2.emoji from public.post_reactions r2
           where r2.post_id = p.id and r2.user_id = p_viewer limit 1) as my_reaction,
         (select count(*) from public.post_comments c
           where c.post_id = p.id)::bigint as comment_count,
         exists (
           select 1 from public.post_saves s
           where s.post_id = p.id and s.user_id = p_viewer
         ) as viewer_has_saved
  from public.posts p
  left join public.visible_profiles pr on pr.id = p.user_id
  where p.id = p_post_id
    and public.posts_visible_to(p, p_viewer)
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
    and (p_before is null or s.created_at < p_before)
  order by s.created_at desc
  limit least(greatest(p_limit, 1), 100)
$$;

-- Trending public posts for the desktop discovery rail.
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
    count(distinct r.id)::bigint as reaction_count
  from public.posts p
  left join public.post_reactions r on r.post_id = p.id
  left join public.visible_profiles pr on pr.id = p.user_id
  where p.visibility = 'everyone'
    and p.user_id <> p_viewer
    and p.created_at > now() - interval '7 days'
  group by p.id, pr.username, pr.display_name, pr.avatar_url
  order by count(distinct r.id) desc, p.created_at desc
  limit least(greatest(p_limit, 1), 50)
$$;

grant execute on function public.get_posts_feed(uuid, int, timestamptz, uuid) to authenticated;
grant execute on function public.get_post(uuid, uuid) to authenticated;
grant execute on function public.get_saved_posts(uuid, int, timestamptz) to authenticated;
grant execute on function public.get_trending_posts(uuid, int) to authenticated;

-- Realtime for comments so a detail view updates live.
alter publication supabase_realtime add table public.post_comments;
alter publication supabase_realtime add table public.post_reactions;
