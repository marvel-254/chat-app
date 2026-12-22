-- Keep the old RPC signatures harmless for already-installed app versions.
-- Supabase Auth's per-IP limits are the trusted sign-in rate control; clients
-- must not be able to lock or reset another email address.

create or replace function public.auth_guard_check(p_email text)
returns jsonb
language sql
immutable
security invoker
set search_path = ''
as $$
  select jsonb_build_object('allowed', true, 'retry_in_seconds', 0);
$$;

create or replace function public.auth_guard_fail(p_email text)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return;
end;
$$;

create or replace function public.auth_guard_reset(p_email text)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return;
end;
$$;

revoke all on function public.auth_guard_check(text) from public, anon, authenticated;
revoke all on function public.auth_guard_fail(text) from public, anon, authenticated;
revoke all on function public.auth_guard_reset(text) from public, anon, authenticated;

-- Legacy clients still call these functions; their compatibility behavior is
-- now a constant allow result and no-op writes, with no email-keyed state.
grant execute on function public.auth_guard_check(text) to anon, authenticated;
grant execute on function public.auth_guard_fail(text) to anon, authenticated;
grant execute on function public.auth_guard_reset(text) to anon, authenticated;

drop table if exists public.auth_guard;