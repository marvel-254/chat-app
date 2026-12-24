-- Fix expires_at to use server time instead of client clock
-- This migration adds a trigger to ensure expires_at is always set with server time

-- Create or replace function to set expires_at with server time
drop function if exists public.set_status_expires_at() cascade;
create function public.set_status_expires_at()
returns trigger language plpgsql security definer set search_path = 'public' as $$
begin
  -- Only set expires_at if not already set or if being updated
  NEW.expires_at = now() + coalesce(NEW.expires_in, interval '7 days');
  return new;
end;
$$;

-- Create trigger on statuses table to set expires_at on insert
drop trigger if exists set_status_expires_at_trigger on public.statuses;
create trigger set_status_expires_at_trigger
  before insert on public.statuses
  for each row
  execute function public.set_status_expires_at();

-- Also update existing rows that might have NULL expires_at
update public.statuses
set expires_at = now() + interval '7 days'
where expires_at is null;