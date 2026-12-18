-- Server-side login rate limiting / lockout guard (replaces client-only cooldown).
-- Tracks failed password attempts per email; escalates lockout after threshold.

create table if not exists public.auth_guard (
  email         text primary key,
  failed_count  integer not null default 0,
  locked_until  timestamptz,
  updated_at    timestamptz not null default now()
);

alter table public.auth_guard enable row level security;
-- No direct client access; only security-definer functions may touch it.
revoke all on public.auth_guard from anon, authenticated;

-- Check: is this email currently locked out?
-- Returns { allowed: bool, locked_until: timestamptz|null, retry_in_seconds: int }
create or replace function public.auth_guard_check(p_email text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  rec public.auth_guard;
  retry_sec int := 0;
begin
  select * into rec from public.auth_guard where email = p_email;
  if rec.locked_until is not null and rec.locked_until > now() then
    retry_sec := greatest(1, ceil(extract(epoch from (rec.locked_until - now())))::int);
    return jsonb_build_object(
      'allowed', false,
      'retry_in_seconds', retry_sec
    );
  end if;
  -- Lock expired: clear the counter so a fresh window starts.
  if rec.locked_until is not null then
    update public.auth_guard set failed_count = 0, locked_until = null, updated_at = now()
    where email = p_email;
  end if;
  return jsonb_build_object('allowed', true, 'retry_in_seconds', 0);
end $$;

-- Record a failed attempt. Lockout escalates:
--   3 fails  -> 5s   (annoy script kids)
--   4 fails  -> 15s
--   5+ fails -> 5 min
create or replace function public.auth_guard_fail(p_email text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  n integer;
  lock_dur interval;
begin
  insert into public.auth_guard (email, failed_count)
  values (p_email, 1)
  on conflict (email) do update
    set failed_count = public.auth_guard.failed_count + 1,
        updated_at = now()
  returning failed_count into n;

  if n < 3 then
    lock_dur := interval '0 seconds';
  elsif n = 3 then
    lock_dur := interval '5 seconds';
  elsif n = 4 then
    lock_dur := interval '15 seconds';
  else
    lock_dur := interval '5 minutes';
  end if;

  update public.auth_guard
  set locked_until = now() + lock_dur
  where email = p_email;
end $$;

-- Clear the guard on successful sign-in.
create or replace function public.auth_guard_reset(p_email text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.auth_guard where email = p_email;
end $$;

grant execute on function public.auth_guard_check(text) to anon, authenticated;
grant execute on function public.auth_guard_fail(text) to anon, authenticated;
grant execute on function public.auth_guard_reset(text) to anon, authenticated;
