-- Bind LiveKit usage to authoritative call sessions and settle to actual duration.
--
-- Tokens may only be issued for a specific active call. The first token for a
-- call reserves an estimate; when the call ends (including expiry/cron paths),
-- the reservation is replaced with the rounded-up connected duration.

create table public.livekit_call_reservations (
  call_id uuid primary key references public.call_sessions(id) on delete cascade,
  month date not null,
  reserved_minutes bigint not null check (reserved_minutes between 1 and 120),
  settled_minutes bigint check (settled_minutes >= 0),
  created_at timestamptz not null default now(),
  settled_at timestamptz,
  check ((settled_at is null) = (settled_minutes is null))
);

alter table public.livekit_call_reservations enable row level security;
revoke all on table public.livekit_call_reservations from public, anon, authenticated;
grant select, insert, update on table public.livekit_call_reservations to service_role;

revoke all on table public.livekit_usage from public, anon, authenticated;
grant select, insert, update, delete on table public.livekit_usage to service_role;

-- The legacy quota RPCs accepted arbitrary client amounts. They are no longer
-- callable by clients; new code uses reserve_livekit_call below.
revoke all on function public.check_livekit_quota(bigint) from public, anon, authenticated;
revoke all on function public.release_livekit_quota(bigint) from public, anon, authenticated;

create or replace function public.reserve_livekit_call(
  p_call_id uuid,
  p_minutes bigint default 30
) returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_month date := date_trunc('month', now())::date;
  v_has_usage boolean;
begin
  if p_call_id is null or p_minutes is null or p_minutes < 1 or p_minutes > 120 then
    raise exception using errcode = '22023', message = 'Invalid LiveKit reservation';
  end if;

  -- Serialize token issuance and settlement with the call's terminal update.
  perform 1
  from public.call_sessions
  where id = p_call_id
    and ended_at is null
    and expires_at > now()
  for update;
  if not found then
    return 'unavailable';
  end if;

  if exists (
    select 1 from public.livekit_call_reservations where call_id = p_call_id
  ) then
    return 'existing';
  end if;

  -- One lock per quota month prevents concurrent calls oversubscribing quota.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('livekit_quota:' || v_month::text, 1102)
  );

  insert into public.livekit_usage as u (month, connection_minutes, updated_at)
  values (v_month, p_minutes, now())
  on conflict (month) do update
    set connection_minutes = u.connection_minutes + excluded.connection_minutes,
        updated_at = now()
    where u.connection_minutes + excluded.connection_minutes <= 5000
  returning true into v_has_usage;

  if not found or v_has_usage is not true then
    return 'quota_exhausted';
  end if;

  insert into public.livekit_call_reservations (call_id, month, reserved_minutes)
  values (p_call_id, v_month, p_minutes);

  return 'reserved';
end $$;

create or replace function public.settle_livekit_call(p_call_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reservation public.livekit_call_reservations;
  v_session public.call_sessions;
  v_actual_minutes bigint;
begin
  select * into v_reservation
  from public.livekit_call_reservations
  where call_id = p_call_id
  for update;

  if not found or v_reservation.settled_at is not null then
    return;
  end if;

  select * into v_session from public.call_sessions where id = p_call_id;
  if not found or v_session.ended_at is null then
    return;
  end if;

  if v_session.connected_at is null then
    v_actual_minutes := 0;
  else
    v_actual_minutes := ceil(
      extract(epoch from greatest(v_session.ended_at - v_session.connected_at,
        interval '0')) / 60.0
    )::bigint;
  end if;

  update public.livekit_usage
  set connection_minutes = greatest(
        0,
        connection_minutes + v_actual_minutes - v_reservation.reserved_minutes
      ),
      updated_at = now()
  where month = v_reservation.month;

  update public.livekit_call_reservations
  set settled_minutes = v_actual_minutes,
      settled_at = now()
  where call_id = p_call_id;
end $$;

create or replace function public.settle_livekit_call_on_end()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.ended_at is not null and old.ended_at is null then
    perform public.settle_livekit_call(new.id);
  end if;
  return new;
end $$;

create trigger call_sessions_settle_livekit
after update of ended_at on public.call_sessions
for each row
when (old.ended_at is null and new.ended_at is not null)
execute function public.settle_livekit_call_on_end();

revoke all on function public.reserve_livekit_call(uuid, bigint) from public, anon, authenticated;
revoke all on function public.settle_livekit_call(uuid) from public, anon, authenticated;
revoke all on function public.settle_livekit_call_on_end() from public, anon, authenticated;
grant execute on function public.reserve_livekit_call(uuid, bigint) to service_role;
grant execute on function public.settle_livekit_call(uuid) to service_role;
