-- Server-side metadata cache for YouTube discovery responses.
-- Only the Edge Function uses service_role; no anon/authenticated policies are
-- granted, so user clients cannot read or write cached rows directly.
create table if not exists public.discover_provider_cache (
  cache_key text primary key,
  provider text not null default 'youtube',
  payload jsonb not null,
  fetched_at timestamptz not null default now(),
  expires_at timestamptz not null
);

create index if not exists idx_discover_provider_cache_expires
  on public.discover_provider_cache (expires_at);

alter table public.discover_provider_cache enable row level security;

-- service_role bypasses RLS and is the only writer (Edge Function server side).
grant select, insert, update, delete on public.discover_provider_cache to service_role;
