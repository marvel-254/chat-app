-- Fix auth_guard_fail function: correct ON CONFLICT reference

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
    set failed_count = auth_guard.failed_count + 1,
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
