-- Debug: add a function to check table contents
create or replace function public.auth_guard_debug(p_email text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  rec public.auth_guard;
begin
  select * into rec from public.auth_guard where email = p_email;
  if not found then
    return jsonb_build_object('found', false);
  end if;
  return jsonb_build_object(
    'found', true,
    'email', rec.email,
    'failed_count', rec.failed_count,
    'locked_until', rec.locked_until,
    'updated_at', rec.updated_at
  );
end $$;
grant execute on function public.auth_guard_debug(text) to anon, authenticated;
