-- Fix for #131: Reaction DoS prevention - limit reactions per message
-- Fix for #132: Circle invite enumeration - add rate limiting and high-entropy codes

-- ============================================================
-- 1. Reaction limits: max 50 reactions per message, max 20 unique emojis per user per message
-- ============================================================

-- Add trigger to enforce reaction limits
create or replace function public.guard_reaction_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  reaction_count int;
  unique_emoji_count int;
begin
  if auth.uid() is null or new.user_id is distinct from auth.uid() then
    raise exception 'sender must be the current user';
  end if;

  -- Check total reactions on this message (prevent DoS via reaction spam)
  select count(*) into reaction_count
    from public.message_reactions
   where message_id = new.message_id;

  if reaction_count >= 50 then
    raise exception 'maximum reactions per message reached (50)';
  end if;

  -- Check unique emojis from this user on this message
  select count(distinct emoji) into unique_emoji_count
    from public.message_reactions
   where message_id = new.message_id
     and user_id = auth.uid();

  if unique_emoji_count >= 20 then
    raise exception 'maximum unique emojis per user per message reached (20)';
  end if;

  return new;
end;
$$;

drop trigger if exists guard_reaction_insert on public.message_reactions;
create trigger guard_reaction_insert
  before insert on public.message_reactions
  for each row execute function public.guard_reaction_insert();

-- ============================================================
-- 2. Circle invite improvements: rate limiting, high-entropy codes, expiry
-- ============================================================

-- Add columns to circle_invites for rate limiting and security
alter table public.circle_invites
  add column if not exists invite_code text,
  add column if not exists expires_at timestamptz default (now() + interval '7 days'),
  add column if not exists max_uses int default 1,
  add column if not exists uses_count int default 0;

-- Create unique index on invite_code for fast lookups
create unique index if not exists circle_invites_invite_code_idx
  on public.circle_invites (invite_code) where invite_code is not null;

-- Create index for rate limiting queries
create index if not exists circle_invites_inviter_created_idx
  on public.circle_invites (inviter_id, created_at desc);

-- Update invite_to_circle to generate high-entropy invite codes and enforce rate limits
create or replace function public.invite_to_circle(
  p_circle_id uuid,
  p_user_id uuid
) returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  v_circle public.circles;
  v_invite_id uuid;
  v_invite_code text;
  recent_invites int;
begin
  if me is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;
  if p_user_id is null or p_user_id = me then
    raise exception using errcode = '22023', message = 'Choose another user';
  end if;

  select * into v_circle from public.circles where id = p_circle_id;
  if not found then
    raise exception using errcode = '42501', message = 'Circle unavailable';
  end if;
  if v_circle.creator_id <> me and not exists (
    select 1 from public.circle_participants cp
    where cp.circle_id = p_circle_id and cp.user_id = me and cp.is_admin is true
  ) then
    raise exception using errcode = '42501', message = 'Only circle admins can invite';
  end if;
  if not exists (select 1 from auth.users where id = p_user_id) then
    raise exception using errcode = '22023', message = 'User not found';
  end if;
  if exists (
    select 1 from public.circle_participants cp
    where cp.circle_id = p_circle_id and cp.user_id = p_user_id
  ) then
    raise exception using errcode = '22023', message = 'Already a member';
  end if;
  if exists (
    select 1 from public.blocked_users b
    where (b.blocker_id, b.blocked_id) in ((me, p_user_id), (p_user_id, me))
  ) then
    raise exception using errcode = '42501', message = 'Invite unavailable';
  end if;

  -- Rate limit: max 20 invites per hour per inviter
  select count(*) into recent_invites
    from public.circle_invites
   where inviter_id = me
     and created_at > now() - interval '1 hour';

  if recent_invites >= 20 then
    raise exception using errcode = '429', message = 'Invite rate limit exceeded. Try again later.';
  end if;

  -- Generate high-entropy invite code (32 bytes = 256 bits)
  v_invite_code := encode(gen_random_bytes(32), 'base64url');

  insert into public.circle_invites (circle_id, invitee_id, inviter_id, status, created_at, responded_at, invite_code, expires_at, max_uses, uses_count)
  values (p_circle_id, p_user_id, me, 'pending', now(), null, v_invite_code, now() + interval '7 days', 1, 0)
  on conflict (circle_id, invitee_id) do update
    set inviter_id = excluded.inviter_id,
        status = 'pending',
        created_at = excluded.created_at,
        responded_at = null,
        invite_code = excluded.invite_code,
        expires_at = excluded.expires_at,
        max_uses = excluded.max_uses,
        uses_count = 0
  returning id into v_invite_id;
  return v_invite_id;
end $$;

-- Add function to accept invite by code (for link-based joining)
create or replace function public.accept_circle_invite_by_code(
  p_invite_code text
) returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_invite public.circle_invites;
begin
  if auth.uid() is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;

  select * into v_invite
    from public.circle_invites
   where invite_code = p_invite_code
     and status = 'pending'
     and (expires_at is null or expires_at > now())
     and uses_count < max_uses
   for update;

  if not found then
    raise exception using errcode = '42501', message = 'Invite unavailable or expired';
  end if;

  if v_invite.invitee_id <> auth.uid() then
    raise exception using errcode = '42501', message = 'Invite unavailable';
  end if;

  if exists (
    select 1 from public.blocked_users b
    where (b.blocker_id, b.blocked_id) in
      ((v_invite.inviter_id, auth.uid()), (auth.uid(), v_invite.inviter_id))
  ) then
    raise exception using errcode = '42501', message = 'Invite unavailable';
  end if;

  insert into public.circle_participants (circle_id, user_id, is_admin)
  values (v_invite.circle_id, auth.uid(), false)
  on conflict (circle_id, user_id) do nothing;

  update public.circle_invites
    set status = 'accepted',
        responded_at = now(),
        uses_count = uses_count + 1
  where id = v_invite.id;
end $$;

grant execute on function public.accept_circle_invite_by_code(text) to authenticated;

-- Add function to get invite details by code (for preview before accepting)
create or replace function public.get_circle_invite_by_code(p_invite_code text)
returns table (
  invite_id uuid,
  circle_id uuid,
  circle_name text,
  avatar_path text,
  inviter_name text,
  created_at timestamptz,
  expires_at timestamptz
)
language sql
volatile
security definer
set search_path = ''
as $$
  select i.id, c.id, c.name, c.avatar_path,
         coalesce(nullif(p.display_name, ''), p.username, 'Someone') as inviter_name,
         i.created_at,
         i.expires_at
  from public.circle_invites i
  join public.circles c on c.id = i.circle_id
  left join public.profiles p on p.id = i.inviter_id
  where i.invite_code = p_invite_code
    and i.status = 'pending'
    and (i.expires_at is null or i.expires_at > now())
    and i.uses_count < i.max_uses;
$$;

grant execute on function public.get_circle_invite_by_code(text) to authenticated;

revoke all on function
  public.invite_to_circle(uuid, uuid),
  public.accept_circle_invite_by_code(text),
  public.get_circle_invite_by_code(text)
  from public, anon;
grant execute on function
  public.invite_to_circle(uuid, uuid),
  public.accept_circle_invite_by_code(text),
  public.get_circle_invite_by_code(text)
  to authenticated;