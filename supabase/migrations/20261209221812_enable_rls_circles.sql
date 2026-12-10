-- Enable RLS on circles and circle_participants tables
-- Issue #257: [Security] Enable RLS on production circles tables
-- The original 20261114010000_circles_basic.sql migration created policies
-- but never enabled RLS on the tables. Policies do not enforce row access
-- while RLS is disabled.

-- Enable RLS on circles
alter table public.circles enable row level security;

-- Enable RLS on circle_participants
alter table public.circle_participants enable row level security;

-- Ensure grants are correct (RLS policies already exist from 20261114010000_circles_basic.sql)
revoke all on public.circles from public, anon;
grant select on public.circles to authenticated;

revoke all on public.circle_participants from public, anon;
grant select on public.circle_participants to authenticated;