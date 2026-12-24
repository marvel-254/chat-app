-- Fix record_last_seen RPC to also record on cold start/launch
drop function if exists public.record_last_seen() cascade;
create function public.record_last_seen()
returns void language plpgsql security definer set search_path = 'public' as $$
begin
  -- Record last_seen timestamp for the authenticated user.
  -- NOTE: profiles keys users on id (not user_id) and stores the timestamp in
  -- last_seen_at (not last_seen).
  update public.profiles
  set last_seen_at = now(),
      updated_at = now()
  where id = auth.uid();
  
  -- Also ensure presence is tracked even on cold start
  -- This function is called from the auth gate on every app start
end;
$$;

-- Grant execution
grant execute on function public.record_last_seen() to authenticated;