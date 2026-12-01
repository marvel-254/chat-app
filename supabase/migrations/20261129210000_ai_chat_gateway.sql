create table private.ai_chat_policy (
  singleton boolean primary key default true check (singleton),
  enabled boolean not null default true,
  rate_window_seconds integer not null check (rate_window_seconds between 1 and 3600),
  max_requests_per_window integer not null check (max_requests_per_window > 0),
  max_turns_per_conversation integer not null check (max_turns_per_conversation > 0),
  max_turns_per_day integer not null check (max_turns_per_day > 0),
  max_request_bytes integer not null check (max_request_bytes between 1024 and 131072),
  max_message_characters integer not null check (max_message_characters between 1 and 16000),
  max_context_messages integer not null check (max_context_messages between 1 and 80),
  max_output_tokens integer not null check (max_output_tokens between 1 and 4096),
  max_output_characters integer not null check (max_output_characters between 1 and 16000),
  request_timeout_ms integer not null check (request_timeout_ms between 1000 and 120000),
  pending_timeout_seconds integer not null check (pending_timeout_seconds between 30 and 600),
  quota_record_retention_days integer not null check (quota_record_retention_days between 1 and 365),
  metrics_retention_days integer not null check (metrics_retention_days between 7 and 730),
  updated_at timestamptz not null default now()
);
insert into private.ai_chat_policy (
  singleton,
  rate_window_seconds,
  max_requests_per_window,
  max_turns_per_conversation,
  max_turns_per_day,
  max_request_bytes,
  max_message_characters,
  max_context_messages,
  max_output_tokens,
  max_output_characters,
  request_timeout_ms,
  pending_timeout_seconds,
  quota_record_retention_days,
  metrics_retention_days
)
values (true, 60, 10, 20, 100, 65536, 4000, 39, 512, 12000, 45000, 120, 30, 90);

create table private.ai_chat_reservations (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  conversation_id uuid not null,
  requested_at timestamptz not null default clock_timestamp(),
  usage_day date not null,
  save_history boolean not null,
  status text not null default 'pending'
    check (status in ('pending', 'succeeded', 'failed')),
  settled_at timestamptz
);
create index ai_chat_reservations_user_recent
  on private.ai_chat_reservations (user_id, requested_at desc);
create index ai_chat_reservations_user_conversation
  on private.ai_chat_reservations (user_id, conversation_id, requested_at desc);
alter table private.ai_chat_reservations enable row level security;
revoke all on private.ai_chat_reservations from public, anon, authenticated, service_role;

create table private.ai_chat_rate_events (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  occurred_at timestamptz not null default clock_timestamp()
);
create index ai_chat_rate_events_user_recent
  on private.ai_chat_rate_events (user_id, occurred_at desc);
alter table private.ai_chat_rate_events enable row level security;
revoke all on private.ai_chat_rate_events from public, anon, authenticated, service_role;

create table private.ai_admin_metrics_daily (
  usage_day date primary key,
  request_count bigint not null default 0 check (request_count >= 0),
  success_count bigint not null default 0 check (success_count >= 0),
  error_count bigint not null default 0 check (error_count >= 0),
  limit_hit_count bigint not null default 0 check (limit_hit_count >= 0)
);
alter table private.ai_admin_metrics_daily enable row level security;
revoke all on private.ai_admin_metrics_daily from public, anon, authenticated, service_role;

create table public.ai_conversations (
  id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null default 'Bestie chat' check (char_length(title) between 1 and 120),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, user_id)
);
create index ai_conversations_owner_recent
  on public.ai_conversations (user_id, updated_at desc);

create table private.ai_chat_conversation_usage (
  user_id uuid not null references auth.users(id) on delete cascade,
  conversation_id uuid not null,
  turn_count integer not null check (turn_count >= 0),
  is_saved boolean not null default false,
  updated_at timestamptz not null default clock_timestamp(),
  primary key (user_id, conversation_id)
);
alter table private.ai_chat_conversation_usage enable row level security;
revoke all on private.ai_chat_conversation_usage from public, anon, authenticated, service_role;

create or replace function private.ai_chat_forget_conversation_usage()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from private.ai_chat_conversation_usage
  where user_id = old.user_id and conversation_id = old.id;
  return old;
end;
$$;
revoke all on function private.ai_chat_forget_conversation_usage() from public, anon, authenticated, service_role;
create trigger ai_chat_forget_conversation_usage
  after delete on public.ai_conversations
  for each row execute function private.ai_chat_forget_conversation_usage();

create table public.ai_chat_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  sequence bigint not null check (sequence > 0),
  role text not null check (role in ('user', 'assistant')),
  content text not null check (char_length(content) between 1 and 16000),
  reservation_id uuid not null,
  message_index smallint not null check (message_index >= 0),
  created_at timestamptz not null default now(),
  foreign key (conversation_id, user_id)
    references public.ai_conversations(id, user_id) on delete cascade,
  unique (conversation_id, sequence),
  unique (reservation_id, message_index)
);
create index ai_chat_messages_owner_order
  on public.ai_chat_messages (user_id, conversation_id, sequence);

alter table public.ai_conversations enable row level security;
alter table public.ai_chat_messages enable row level security;
revoke all on public.ai_conversations, public.ai_chat_messages from public, anon, authenticated;
grant select, delete on public.ai_conversations, public.ai_chat_messages to authenticated;
grant select, insert, update, delete on public.ai_conversations, public.ai_chat_messages to service_role;
create policy ai_conversations_owner_select on public.ai_conversations
  for select to authenticated using (user_id = (select auth.uid()));
create policy ai_conversations_owner_delete on public.ai_conversations
  for delete to authenticated using (user_id = (select auth.uid()));
create policy ai_chat_messages_owner_select on public.ai_chat_messages
  for select to authenticated
  using (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.ai_conversations c
      where c.id = conversation_id and c.user_id = (select auth.uid())
    )
  );
create policy ai_chat_messages_owner_delete on public.ai_chat_messages
  for delete to authenticated
  using (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.ai_conversations c
      where c.id = conversation_id and c.user_id = (select auth.uid())
    )
  );

create or replace function private.ai_chat_limits(
  p_user_id uuid,
  p_conversation_id uuid,
  p_now timestamptz
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_policy private.ai_chat_policy;
  v_rate_used bigint;
  v_rate_allowed boolean;
  v_conversation_used bigint;
  v_daily_used bigint;
  v_oldest_request timestamptz;
begin
  select * into v_policy
  from private.ai_chat_policy
  where singleton = true and enabled;
  if not found then
    raise exception using errcode = '55000', message = 'AI usage policy is unavailable';
  end if;

  select
    count(*) filter (
      where r.usage_day = (p_now at time zone 'UTC')::date
        and (r.status = 'succeeded' or (
          r.status = 'pending'
          and r.requested_at >= p_now - make_interval(secs => v_policy.pending_timeout_seconds)
        ))
    )
  into v_daily_used
  from private.ai_chat_reservations r
  where r.user_id = p_user_id;

  select count(*), min(e.occurred_at)
  into v_rate_used, v_oldest_request
  from private.ai_chat_rate_events e
  where e.user_id = p_user_id
    and e.occurred_at >= p_now - make_interval(secs => v_policy.rate_window_seconds);

  v_rate_allowed := v_rate_used <= v_policy.max_requests_per_window;

  select coalesce((
    select u.turn_count
    from private.ai_chat_conversation_usage u
    where u.user_id = p_user_id and u.conversation_id = p_conversation_id
  ), 0) into v_conversation_used;

  return jsonb_build_object(
    'rateRemaining', greatest(0, v_policy.max_requests_per_window - v_rate_used),
    'rateAllowed', v_rate_allowed,
    'conversationRemaining', greatest(
      0,
      v_policy.max_turns_per_conversation - v_conversation_used
    ),
    'dailyRemaining', greatest(0, v_policy.max_turns_per_day - v_daily_used),
    'rateResetAt', case
      when v_oldest_request is null then null
      else v_oldest_request + make_interval(secs => v_policy.rate_window_seconds)
    end,
    'dailyResetAt',
      (((p_now at time zone 'UTC')::date + 1)::timestamp at time zone 'UTC'),
    'maxRequestBytes', v_policy.max_request_bytes,
    'maxMessageCharacters', v_policy.max_message_characters,
    'maxContextMessages', v_policy.max_context_messages,
    'maxOutputTokens', v_policy.max_output_tokens,
    'maxOutputCharacters', v_policy.max_output_characters,
    'requestTimeoutMs', v_policy.request_timeout_ms
  );
end;
$$;
revoke all on function private.ai_chat_limits(uuid, uuid, timestamptz)
  from public, anon, authenticated, service_role;

create or replace function private.ai_chat_reap_pending(
  p_user_id uuid,
  p_now timestamptz,
  p_pending_timeout_seconds integer
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reservation private.ai_chat_reservations;
  v_turn_count integer;
begin
  for v_reservation in
    select * from private.ai_chat_reservations r
    where r.user_id = p_user_id
      and r.status = 'pending'
      and r.requested_at < p_now - make_interval(secs => p_pending_timeout_seconds)
    for update
  loop
    update private.ai_chat_reservations
    set status = 'failed', settled_at = p_now
    where id = v_reservation.id;

    update private.ai_chat_conversation_usage
    set turn_count = greatest(0, turn_count - 1), updated_at = p_now
    where user_id = v_reservation.user_id
      and conversation_id = v_reservation.conversation_id;

    delete from private.ai_chat_conversation_usage
    where user_id = v_reservation.user_id
      and conversation_id = v_reservation.conversation_id
      and turn_count = 0
      and not is_saved;

    if v_reservation.save_history then
      select u.turn_count into v_turn_count
      from private.ai_chat_conversation_usage u
      where u.user_id = v_reservation.user_id
        and u.conversation_id = v_reservation.conversation_id;
      if coalesce(v_turn_count, 0) = 0 and not exists (
        select 1 from public.ai_chat_messages m
        where m.user_id = v_reservation.user_id
          and m.conversation_id = v_reservation.conversation_id
      ) then
        delete from public.ai_conversations
        where user_id = v_reservation.user_id
          and id = v_reservation.conversation_id;
      end if;
    end if;

    update private.ai_admin_metrics_daily
    set error_count = error_count + 1
    where usage_day = v_reservation.usage_day;
  end loop;
end;
$$;
revoke all on function private.ai_chat_reap_pending(uuid, timestamptz, integer)
  from public, anon, authenticated, service_role;

create or replace function public.ai_chat_reserve_turn(
  p_user_id uuid,
  p_conversation_id uuid,
  p_save_history boolean
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_policy private.ai_chat_policy;
  v_now timestamptz := clock_timestamp();
  v_usage_day date;
  v_limits jsonb;
  v_reservation_id uuid;
  v_reason text;
begin
  if coalesce(auth.jwt()->>'role', '') <> 'service_role' then
    raise exception using errcode = '42501', message = 'Server quota access required';
  end if;
  if p_user_id is null or p_conversation_id is null or p_save_history is null then
    raise exception using errcode = '22023', message = 'Invalid quota request';
  end if;

  select * into v_policy
  from private.ai_chat_policy
  where singleton = true and enabled;
  if not found then
    raise exception using errcode = '55000', message = 'AI usage policy is unavailable';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('ai-chat-user:' || p_user_id::text, 0)
  );
  if p_save_history then
    perform pg_catalog.pg_advisory_xact_lock(
      pg_catalog.hashtextextended('ai-chat-conversation:' || p_conversation_id::text, 0)
    );
  end if;
  perform private.ai_chat_reap_pending(
    p_user_id,
    v_now,
    v_policy.pending_timeout_seconds
  );
  v_usage_day := (v_now at time zone 'UTC')::date;

  insert into private.ai_admin_metrics_daily (usage_day)
  values (v_usage_day)
  on conflict (usage_day) do nothing;
  update private.ai_admin_metrics_daily
  set request_count = request_count + 1
  where usage_day = v_usage_day;
  insert into private.ai_chat_rate_events (user_id, occurred_at)
  values (p_user_id, v_now);

  if p_save_history and exists (
    select 1 from public.ai_conversations c
    where c.id = p_conversation_id and c.user_id <> p_user_id
  ) then
    update private.ai_admin_metrics_daily
    set error_count = error_count + 1
    where usage_day = v_usage_day;
    return jsonb_build_object(
      'allowed', false,
      'reason', 'conversation_unavailable',
      'limits', private.ai_chat_limits(p_user_id, p_conversation_id, v_now)
    );
  end if;

  v_limits := private.ai_chat_limits(p_user_id, p_conversation_id, v_now);
  if not coalesce((v_limits->>'rateAllowed')::boolean, false) then
    v_reason := 'rate_limit';
  elsif coalesce((v_limits->>'conversationRemaining')::integer, 0) <= 0 then
    v_reason := 'conversation_limit';
  elsif coalesce((v_limits->>'dailyRemaining')::integer, 0) <= 0 then
    v_reason := 'daily_limit';
  end if;

  if v_reason is not null then
    update private.ai_admin_metrics_daily
    set limit_hit_count = limit_hit_count + 1
    where usage_day = v_usage_day;
    return jsonb_build_object('allowed', false, 'reason', v_reason, 'limits', v_limits);
  end if;

  if p_save_history then
    insert into public.ai_conversations (id, user_id)
    values (p_conversation_id, p_user_id)
    on conflict (id) do nothing;
  end if;

  insert into private.ai_chat_reservations (
    user_id,
    conversation_id,
    requested_at,
    usage_day,
    save_history
  )
  values (p_user_id, p_conversation_id, v_now, v_usage_day, p_save_history)
  returning id into v_reservation_id;

  insert into private.ai_chat_conversation_usage as current_usage (
    user_id,
    conversation_id,
    turn_count,
    is_saved,
    updated_at
  )
  values (p_user_id, p_conversation_id, 1, p_save_history, v_now)
  on conflict (user_id, conversation_id) do update
  set turn_count = current_usage.turn_count + 1,
      is_saved = current_usage.is_saved or excluded.is_saved,
      updated_at = v_now;

  v_limits := private.ai_chat_limits(p_user_id, p_conversation_id, v_now);
  return jsonb_build_object(
    'allowed', true,
    'reservationId', v_reservation_id,
    'limits', v_limits
  );
end;
$$;
revoke all on function public.ai_chat_reserve_turn(uuid, uuid, boolean) from public, anon, authenticated;
grant execute on function public.ai_chat_reserve_turn(uuid, uuid, boolean) to service_role;

create or replace function public.ai_chat_settle_turn(
  p_reservation_id uuid,
  p_succeeded boolean
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reservation private.ai_chat_reservations;
  v_now timestamptz := clock_timestamp();
  v_turn_count integer;
begin
  if coalesce(auth.jwt()->>'role', '') <> 'service_role' then
    raise exception using errcode = '42501', message = 'Server quota access required';
  end if;
  if p_reservation_id is null or p_succeeded is null then
    raise exception using errcode = '22023', message = 'Invalid quota settlement';
  end if;

  select * into v_reservation
  from private.ai_chat_reservations
  where id = p_reservation_id;
  if not found then
    raise exception using errcode = '22023', message = 'Quota reservation is unavailable';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('ai-chat-user:' || v_reservation.user_id::text, 0)
  );

  select * into v_reservation
  from private.ai_chat_reservations
  where id = p_reservation_id
  for update;
  if not found then
    raise exception using errcode = '22023', message = 'Quota reservation is unavailable';
  end if;

  if v_reservation.status = 'pending' then
    update private.ai_chat_reservations
    set status = case when p_succeeded then 'succeeded' else 'failed' end,
        settled_at = v_now
    where id = p_reservation_id;

    update private.ai_admin_metrics_daily
    set success_count = success_count + case when p_succeeded then 1 else 0 end,
        error_count = error_count + case when p_succeeded then 0 else 1 end
    where usage_day = v_reservation.usage_day;

    if not p_succeeded then
      update private.ai_chat_conversation_usage
      set turn_count = greatest(0, turn_count - 1), updated_at = v_now
      where user_id = v_reservation.user_id
        and conversation_id = v_reservation.conversation_id;

      delete from private.ai_chat_conversation_usage
      where user_id = v_reservation.user_id
        and conversation_id = v_reservation.conversation_id
        and turn_count = 0
        and not is_saved;

      if v_reservation.save_history then
        select u.turn_count into v_turn_count
        from private.ai_chat_conversation_usage u
        where u.user_id = v_reservation.user_id
          and u.conversation_id = v_reservation.conversation_id;
        if coalesce(v_turn_count, 0) = 0 and not exists (
          select 1 from public.ai_chat_messages m
          where m.user_id = v_reservation.user_id
            and m.conversation_id = v_reservation.conversation_id
        ) then
          delete from public.ai_conversations
          where user_id = v_reservation.user_id
            and id = v_reservation.conversation_id;
        end if;
      end if;
    end if;
  end if;

  return jsonb_build_object(
    'limits', private.ai_chat_limits(
      v_reservation.user_id,
      v_reservation.conversation_id,
      v_now
    )
  );
end;
$$;
revoke all on function public.ai_chat_settle_turn(uuid, boolean) from public, anon, authenticated;
grant execute on function public.ai_chat_settle_turn(uuid, boolean) to service_role;

create or replace function public.ai_chat_provider_key()
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_key text;
begin
  if coalesce(auth.jwt()->>'role', '') <> 'service_role' then
    raise exception using errcode = '42501', message = 'Server provider access required';
  end if;

  select d.decrypted_secret into v_key
  from private.ai_provider_key_state s
  join vault.decrypted_secrets d on d.id = s.secret_id
  where s.singleton = true;
  return v_key;
end;
$$;
revoke all on function public.ai_chat_provider_key() from public, anon, authenticated;
grant execute on function public.ai_chat_provider_key() to service_role;

create or replace function public.ai_chat_persist_turn(
  p_user_id uuid,
  p_conversation_id uuid,
  p_reservation_id uuid,
  p_messages jsonb,
  p_title text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid;
  v_message jsonb;
  v_role text;
  v_content text;
  v_expected_role text := 'user';
  v_index integer := 0;
  v_sequence bigint;
begin
  if coalesce(auth.jwt()->>'role', '') <> 'service_role' then
    raise exception using errcode = '42501', message = 'Server transcript access required';
  end if;
  if p_user_id is null or p_conversation_id is null or p_reservation_id is null
    or jsonb_typeof(p_messages) is distinct from 'array'
    or jsonb_array_length(p_messages) not between 2 and 40
    or p_title is null or char_length(p_title) not between 1 and 120 then
    raise exception using errcode = '22023', message = 'Invalid saved conversation';
  end if;

  if not exists (
    select 1 from private.ai_chat_reservations r
    where r.id = p_reservation_id
      and r.user_id = p_user_id
      and r.conversation_id = p_conversation_id
      and r.save_history
      and r.status = 'pending'
  ) then
    raise exception using errcode = '42501', message = 'Saved conversation unavailable';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('ai-chat-conversation:' || p_conversation_id::text, 0)
  );
  select c.user_id into v_user_id
  from public.ai_conversations c
  where c.id = p_conversation_id
  for update;

  if v_user_id is not null and v_user_id <> p_user_id then
    raise exception using errcode = '42501', message = 'Saved conversation unavailable';
  end if;
  if v_user_id is null then
    insert into public.ai_conversations (id, user_id, title)
    values (p_conversation_id, p_user_id, left(btrim(p_title), 120));
  else
    if exists (
      select 1 from public.ai_chat_messages m
      where m.conversation_id = p_conversation_id and m.user_id = p_user_id
    ) then
      update public.ai_conversations
      set updated_at = clock_timestamp()
      where id = p_conversation_id and user_id = p_user_id;
    else
      update public.ai_conversations
      set title = left(btrim(p_title), 120), updated_at = clock_timestamp()
      where id = p_conversation_id and user_id = p_user_id;
    end if;
  end if;

  select coalesce(max(m.sequence), 0) + 1 into v_sequence
  from public.ai_chat_messages m
  where m.conversation_id = p_conversation_id;

  for v_message in select value from jsonb_array_elements(p_messages)
  loop
    v_role := v_message->>'role';
    v_content := v_message->>'content';
    if jsonb_typeof(v_message) is distinct from 'object'
      or v_role is distinct from v_expected_role
      or v_content is null
      or btrim(v_content) = ''
      or char_length(v_content) > 16000 then
      raise exception using errcode = '22023', message = 'Invalid saved message sequence';
    end if;

    insert into public.ai_chat_messages (
      conversation_id,
      user_id,
      sequence,
      role,
      content,
      reservation_id,
      message_index
    )
    values (
      p_conversation_id,
      p_user_id,
      v_sequence + v_index,
      v_role,
      v_content,
      p_reservation_id,
      v_index
    )
    on conflict (reservation_id, message_index) do nothing;

    v_expected_role := case v_role when 'user' then 'assistant' else 'user' end;
    v_index := v_index + 1;
  end loop;

  if v_expected_role <> 'user' then
    raise exception using errcode = '22023', message = 'Incomplete saved message sequence';
  end if;
end;
$$;
revoke all on function public.ai_chat_persist_turn(uuid, uuid, uuid, jsonb, text)
  from public, anon, authenticated;
grant execute on function public.ai_chat_persist_turn(uuid, uuid, uuid, jsonb, text)
  to service_role;

create or replace function public.ai_admin_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_state private.ai_provider_key_state;
  v_configured boolean;
  v_history jsonb;
  v_metrics jsonb;
begin
  if not public.is_ai_operator(false) then
    raise exception using errcode = '42501', message = 'Operator access required';
  end if;

  select * into v_state
  from private.ai_provider_key_state
  where singleton = true;
  v_configured := found;

  select coalesce(
    jsonb_agg(
      jsonb_build_object('version', history.key_version, 'rotatedAt', history.created_at)
      order by history.created_at desc
    ),
    '[]'::jsonb
  ) into v_history
  from (
    select key_version, created_at
    from private.ai_admin_audit
    where action = 'provider_key_rotated'
    order by created_at desc
    limit 10
  ) history;

  select jsonb_build_object(
    'periodDays', 7,
    'requests', coalesce(sum(m.request_count), 0),
    'successes', coalesce(sum(m.success_count), 0),
    'errors', coalesce(sum(m.error_count), 0),
    'limitHits', coalesce(sum(m.limit_hit_count), 0)
  ) into v_metrics
  from private.ai_admin_metrics_daily m
  where m.usage_day >= (now() at time zone 'UTC')::date - 6;

  return jsonb_build_object(
    'provider', jsonb_build_object(
      'name', 'inference.dahl.global',
      'configured', v_configured,
      'activeVersion', case when v_configured then v_state.version else null end,
      'rotatedAt', case when v_configured then v_state.rotated_at else null end,
      'connectivity', 'not_checked'
    ),
    'rotationHistory', v_history,
    'metrics', v_metrics
  );
end;
$$;
revoke all on function public.ai_admin_status() from public, anon;
grant execute on function public.ai_admin_status() to authenticated;

create or replace function public.ai_chat_cleanup()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_policy private.ai_chat_policy;
begin
  select * into v_policy from private.ai_chat_policy where singleton = true;
  if not found then return; end if;

  delete from private.ai_chat_reservations
  where requested_at < now() - make_interval(days => v_policy.quota_record_retention_days);
  delete from private.ai_chat_rate_events
  where occurred_at < now() - make_interval(days => v_policy.quota_record_retention_days);
  delete from private.ai_chat_conversation_usage
  where not is_saved
    and updated_at < now() - make_interval(days => v_policy.quota_record_retention_days);
  delete from private.ai_admin_metrics_daily
  where usage_day < (now() at time zone 'UTC')::date - v_policy.metrics_retention_days;
end;
$$;
revoke all on function public.ai_chat_cleanup() from public, anon, authenticated, service_role;

do $cron$
begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron') then
    return;
  end if;
  if not exists (select 1 from cron.job where jobname = 'ai-chat-usage-cleanup') then
    perform cron.schedule(
      'ai-chat-usage-cleanup',
      '20 3 * * *',
      'select public.ai_chat_cleanup();'
    );
  end if;
end;
$cron$;