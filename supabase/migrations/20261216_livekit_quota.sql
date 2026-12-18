-- LiveKit quota tracking for free tier (5,000 connection-minutes/month)

create table if not exists public.livekit_usage (
  month date not null primary key, -- first day of month
  connection_minutes bigint not null default 0,
  updated_at timestamptz not null default now()
);

alter table public.livekit_usage enable row level security;

-- Only service role can write; authenticated users can read their own usage
create policy "service role full access" on public.livekit_usage
  for all to service_role using (true);

create policy "users can read usage" on public.livekit_usage
  for select to authenticated using (true);

-- Function to atomically check and reserve quota
create or replace function public.check_livekit_quota(p_minutes bigint)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  v_month date := date_trunc('month', now())::date;
  v_current bigint;
begin
  select connection_minutes into v_current
  from public.livekit_usage
  where month = v_month;

  if v_current is null then
    insert into public.livekit_usage (month, connection_minutes)
    values (v_month, p_minutes)
    on conflict (month) do update set
      connection_minutes = public.livekit_usage.connection_minutes + p_minutes,
      updated_at = now();
    return true;
  end if;

  -- Free tier: 5000 minutes/month
  if v_current + p_minutes > 5000 then
    return false; -- quota exhausted
  end if;

  update public.livekit_usage
  set connection_minutes = connection_minutes + p_minutes,
      updated_at = now()
  where month = v_month;

  return true;
end $$;

grant execute on function public.check_livekit_quota(bigint) to authenticated;
grant execute on function public.check_livekit_quota(bigint) to service_role;

-- Function to release unused quota (e.g., call ended early)
create or replace function public.release_livekit_quota(p_minutes bigint)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_month date := date_trunc('month', now())::date;
begin
  update public.livekit_usage
  set connection_minutes = greatest(0, connection_minutes - p_minutes),
      updated_at = now()
  where month = v_month;
end $$;

grant execute on function public.release_livekit_quota(bigint) to authenticated;
grant execute on function public.release_livekit_quota(bigint) to service_role;
