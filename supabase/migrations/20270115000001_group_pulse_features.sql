-- ============================================================
-- Group Pulse: Announcements, Events, Topics, and Media
-- ============================================================

-- ------------------------------------------------------------
-- Group Announcements table
-- ------------------------------------------------------------
create table if not exists public.group_announcements (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups(id) on delete cascade,
  admin_id uuid not null references auth.users(id) on delete cascade,
  content text not null check (char_length(btrim(content)) > 0),
  title text check (title is null or char_length(btrim(title)) > 0),
  media_path text check (media_path is null or char_length(media_path) <= 512),
  media_type text check (media_type is null or media_type in ('image', 'video', 'file')),
  pinned boolean not null default false,
  read_by uuid[] not null default '{}',
  expires_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists group_announcements_group_idx
  on public.group_announcements (group_id, pinned desc, created_at desc);
create index if not exists group_announcements_admin_idx
  on public.group_announcements (admin_id);

-- RLS policies
alter table public.group_announcements enable row level security;

revoke all on public.group_announcements from public, anon, authenticated;
grant select on public.group_announcements to authenticated;

-- Policy: group members can read announcements
drop policy if exists "Announcements read" on public.group_announcements;
create policy "Announcements read" on public.group_announcements
  for select to authenticated using (public.is_group_member(group_id));

-- Policy: admins can publish announcements
drop policy if exists "Announcements insert by admin" on public.group_announcements;
create policy "Announcements insert by admin" on public.group_announcements
  for insert to authenticated with check (public.is_group_admin(group_id));

-- Policy: group admins can update their own announcements
drop policy if exists "Announcements update by admin" on public.group_announcements;
create policy "Announcements update by admin" on public.group_announcements
  for update to authenticated using (
    public.is_group_admin(group_id) and admin_id = (select auth.uid())
  );

-- Policy: group admins can delete their own announcements
drop policy if exists "Announcements delete by admin" on public.group_announcements;
create policy "Announcements delete by admin" on public.group_announcements
  for delete to authenticated using (
    public.is_group_admin(group_id) and admin_id = (select auth.uid())
  );

-- ------------------------------------------------------------
-- Group Events table
-- ------------------------------------------------------------
create table if not exists public.group_events (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups(id) on delete cascade,
  creator_id uuid not null references auth.users(id) on delete cascade,
  title text not null check (char_length(btrim(title)) > 0),
  description text check (description is null or char_length(btrim(description)) > 0),
  start_date_time timestamptz not null,
  end_date_time timestamptz not null,
  timezone text,
  location text,
  online_meeting_url text,
  plus_one_support boolean not null default false,
  attendance_limit integer check (attendance_limit > 0),
  pinned boolean not null default false,
  cancelled boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists group_events_group_idx
  on public.group_events (group_id, start_date_time);
create index if not exists group_events_creator_idx
  on public.group_events (creator_id);

-- RLS policies
alter table public.group_events enable row level security;

revoke all on public.group_events from public, anon, authenticated;
grant select on public.group_events to authenticated;

-- Policy: group members can view events
drop policy if exists "Events read" on public.group_events;
create policy "Events read" on public.group_events
  for select to authenticated using (public.is_group_member(group_id));

-- Policy: group admins can manage events
drop policy if exists "Events management by admin" on public.group_events;
create policy "Events management by admin" on public.group_events
  for all to authenticated using (public.is_group_admin(group_id));

-- ------------------------------------------------------------
-- Group Topics table
-- ------------------------------------------------------------
create table if not exists public.group_topics (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups(id) on delete cascade,
  name text not null check (char_length(btrim(name)) > 0),
  description text check (description is null or char_length(btrim(description)) > 0),
  icon text check (icon is null or char_length(btrim(icon)) > 0),
  is_general boolean not null default false,
  message_count integer not null default 0,
  unread_count integer not null default 0,
  notification_preference text not null default 'all_messages'
    check (notification_preference in ('all_messages', 'mentions_only', 'replies_only', 'muted')),
  -- Plain uuid: the referenced message table (group_messages) is not created
  -- by any migration and is not read by the client, so we intentionally store
  -- the id without a foreign key to avoid a hard dependency on a table that
  -- may not exist in every environment.
  pinned_message_id uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists group_topics_group_idx
  on public.group_topics (group_id, is_general desc);
create index if not exists group_topics_pinned_idx
  on public.group_topics (group_id, pinned_message_id);

-- RLS policies
alter table public.group_topics enable row level security;

revoke all on public.group_topics from public, anon, authenticated;
grant select on public.group_topics to authenticated;

-- Policy: group members can view topics
drop policy if exists "Topics read" on public.group_topics;
create policy "Topics read" on public.group_topics
  for select to authenticated using (public.is_group_member(group_id));

-- Policy: group admins can manage topics
drop policy if exists "Topics management by admin" on public.group_topics;
create policy "Topics management by admin" on public.group_topics
  for all to authenticated using (public.is_group_admin(group_id));

-- ------------------------------------------------------------
-- Group Media table
-- ------------------------------------------------------------
create table if not exists public.group_media (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups(id) on delete cascade,
  message_id uuid references public.messages(id) on delete set null,
  uploader_id uuid not null references auth.users(id) on delete cascade,
  url text not null check (char_length(btrim(url)) > 0),
  media_type text not null check (media_type in ('photo', 'video', 'document', 'link')),
  caption text check (char_length(caption) <= 500),
  width integer,
  height integer,
  file_size integer,
  created_at timestamptz not null default now()
);

create index if not exists group_media_group_idx
  on public.group_media (group_id, created_at desc);
create index if not exists group_media_uploader_idx
  on public.group_media (uploader_id);

-- RLS policies
alter table public.group_media enable row level security;

revoke all on public.group_media from public, anon, authenticated;
grant select on public.group_media to authenticated;

-- Policy: group members can view media
drop policy if exists "Media read" on public.group_media;
create policy "Media read" on public.group_media
  for select to authenticated using (public.is_group_member(group_id));

-- Policy: group admins can upload media
drop policy if exists "Media insert by admin" on public.group_media;
create policy "Media insert by admin" on public.group_media
  for insert to authenticated with check (public.is_group_admin(group_id));
-- ------------------------------------------------------------
-- Group Pulse RPC Functions
-- ------------------------------------------------------------

-- Create group announcement
drop function if exists public.create_group_announcement(uuid, text, text, text, text);
create function public.create_group_announcement(
  p_group_id uuid,
  p_title text,
  p_content text,
  p_media_path text,
  p_media_type text
) returns text language sql security invoker as $$
  insert into public.group_announcements (group_id, admin_id, content, title, media_path, media_type)
  values (
    p_group_id,
    auth.uid(),
    p_content,
    p_title,
    p_media_path,
    p_media_type
  )
  returning id::text;
$$;

-- Acknowledge group announcement
drop function if exists public.acknowledge_group_announcement(uuid, text);
create function public.acknowledge_group_announcement(
  p_group_id uuid,
  p_announcement_id text
) returns void language sql security definer as $$
  update public.group_announcements set read_by = read_by || array[auth.uid()]
  where id::text = p_announcement_id;
$$;

-- Create group event
drop function if exists public.create_group_event(uuid, text, text, timestamptz, timestamptz, text, text, text, uuid, boolean, integer);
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
) returns text language sql security invoker as $$
  insert into public.group_events (group_id, creator_id, title, description, start_date_time, end_date_time, timezone, location, online_meeting_url, plus_one_support, attendance_limit)
  values (
    p_group_id,
    p_creator_id,
    p_title,
    p_description,
    p_start_date_time,
    p_end_date_time,
    p_timezone,
    p_location,
    p_online_meeting_url,
    p_plus_one_support,
    p_attendance_limit
  )
  returning id::text;
$$;

-- Set event RSVP
drop function if exists public.set_event_rsvp(uuid, text, text);
create function public.set_event_rsvp(
  p_group_id uuid,
  p_event_id text,
  p_rsvp_state text
) returns void language sql security definer as $$
  -- Simple RSVP state tracking; could expand with a dedicated table later
  update public.group_events set 
    -- Store RSVP in a future dedicated table or metadata
    updated_at = now()
  where id::text = p_event_id;
$$;

-- Create group topic
drop function if exists public.create_group_topic(uuid, text, text, text);
create function public.create_group_topic(
  p_group_id uuid,
  p_name text,
  p_description text,
  p_icon text
) returns text language sql security invoker as $$
  insert into public.group_topics (group_id, name, description, icon)
  values (
    p_group_id,
    p_name,
    p_description,
    p_icon
  )
  returning id::text;
$$;

-- Get group announcements (existing, already in migration)
drop function if exists public.get_group_announcements(uuid);
create function public.get_group_announcements(p_group_id uuid) returns setof public.group_announcements language sql security definer as $$
  select * from public.group_announcements where group_id = p_group_id order by not pinned, created_at desc;
$$;

-- Get group events (existing, already in migration)
drop function if exists public.get_group_events(uuid);
create function public.get_group_events(p_group_id uuid) returns setof public.group_events language sql security definer as $$
  select * from public.group_events where group_id = p_group_id order by start_date_time;
$$;

-- Get group topics (existing, already in migration)
drop function if exists public.get_group_topics(uuid);
create function public.get_group_topics(p_group_id uuid) returns setof public.group_topics language sql security definer as $$
  select * from public.group_topics where group_id = p_group_id;
$$;

-- Get group media (existing, already in migration)
drop function if exists public.get_group_media(uuid);
create function public.get_group_media(p_group_id uuid) returns setof public.group_media language sql security definer as $$
  select * from public.group_media where group_id = p_group_id order by created_at desc;
$$;
