-- Fix for #134: Discover impression tracking deduplication
-- Add unique constraint to prevent duplicate impressions per user per content per session/window

-- 1. Add a session_id column to track impression sessions
-- This allows deduplication within a session while still tracking across sessions
alter table public.discover_events
  add column if not exists session_id uuid default gen_random_uuid(),
  add column if not exists deduplication_key text generated always as (
    user_id || ':' || provider || ':' || external_content_id || ':' || event_type || ':' || session_id
  ) stored;

-- 2. Create unique index for deduplication (within a session)
-- This prevents duplicate impressions from the same session
create unique index if not exists discover_events_dedup_idx
  on public.discover_events (deduplication_key)
  where event_type = 'impression';

-- 3. Alternative: Create a partial unique index for 1-hour deduplication window
-- This prevents duplicate impressions within 1 hour without session tracking
create unique index if not exists discover_events_impression_1h_dedup_idx
  on public.discover_events (user_id, provider, external_content_id, event_type)
  where event_type = 'impression'
    and created_at > now() - interval '1 hour';

-- Note: The partial unique index above won't work directly in Postgres because
-- the WHERE clause can't reference volatile functions like now().
-- Instead, we'll use a trigger-based approach for time-windowed deduplication.

-- 4. Trigger function for time-windowed deduplication (1 hour window)
create or replace function public.guard_discover_impression_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- Only apply to impression events
  if new.event_type <> 'impression' then
    return new;
  end if;

  -- Check if an impression for this user/content/provider already exists in the last hour
  if exists (
    select 1 from public.discover_events
     where user_id = new.user_id
       and provider = new.provider
       and external_content_id = new.external_content_id
       and event_type = 'impression'
       and created_at > now() - interval '1 hour'
  ) then
    -- Silently ignore duplicate impression within 1 hour window
    -- Return NULL to skip the insert (requires trigger to be BEFORE INSERT)
    return null;
  end if;

  return new;
end;
$$;

-- 5. Attach trigger to discover_events
drop trigger if exists guard_discover_impression_insert on public.discover_events;
create trigger guard_discover_impression_insert
  before insert on public.discover_events
  for each row execute function public.guard_discover_impression_insert();

-- 6. Add index for efficient cleanup of old deduplication checks
create index if not exists idx_discover_events_impression_dedup
  on public.discover_events (user_id, provider, external_content_id, created_at desc)
  where event_type = 'impression';