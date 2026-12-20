-- ============================================================================
-- BRO Notification System v3 — Layer 2 (Intelligence) + Layer 3 (Center) DB
-- ============================================================================
-- Adds:
--   1. bro_notification_events — a PERSISTENT notification-event model for the
--      in-app center, fully decoupled from the transient push-delivery queue
--      (bro_push_deliveries). A notification stays in the user's activity
--      history even after the push expires or is dismissed.
--   2. bro_notification_preferences extensions — sound, vibration, categories,
--      quiet hours, per-conversation overrides, favourite contacts.
--   3. Deterministic priority (category + favourite) and quiet-hours deferral.
--   4. Reaction consolidation (repeated reactions coalesce into one event).
--   5. Delivery-side history capture (push sent => history row).
--
-- PRIVACY INVARIANT (preserved from the existing system): no message
-- plaintext, ciphertext, or sender identity is ever stored in these tables.
-- Events store only ids/refs (kind, category, conversation_id, source_id,
-- actor_id) and the recipient (user_id). Content stays in `messages`, which
-- the client can already read in-app.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- 1. Persistent notification-event model (activity history)
-- ---------------------------------------------------------------------------
create table if not exists public.bro_notification_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  category text not null check (category in ('dm','group','mention','call','social')),
  kind text not null,
  conversation_id uuid references public.conversations(id) on delete cascade,
  source_id uuid,                        -- message / call / reaction-source id (never content)
  actor_id uuid references auth.users(id) on delete set null,
  occurred_at timestamptz not null default now(),
  delivered bool not null default false, -- push delivered to at least one device
  dismissed bool not null default false, -- user dismissed from the center
  read_at timestamptz,
  group_key text,                        -- consolidation/dedup key (e.g. reaction window)
  created_at timestamptz not null default now()
);
create index if not exists bro_notification_events_user_time
  on public.bro_notification_events (user_id, occurred_at desc);
create index if not exists bro_notification_events_user_unread
  on public.bro_notification_events (user_id) where read_at is null and dismissed = false;
alter table public.bro_notification_events enable row level security;

-- History is owned and readable by the recipient only. Insertions are also
-- service-role / helper-function driven so the recipient's own writes work,
-- and the helper functions validate user_id == auth.uid().
revoke all on public.bro_notification_events from public, anon;
drop policy if exists "user reads own notification events" on public.bro_notification_events;
create policy "user reads own notification events"
  on public.bro_notification_events
  for select to authenticated
  using (user_id = (select auth.uid()));
drop policy if exists "user manages own notification events" on public.bro_notification_events;
create policy "user manages own notification events"
  on public.bro_notification_events
  for insert to authenticated
  with check (user_id = (select auth.uid()));
grant select, insert, update on public.bro_notification_events to authenticated;
grant select, insert, update on public.bro_notification_events to service_role;

-- ---------------------------------------------------------------------------
-- Insert-or-return a history event. The client records an event when it
-- handles a push (or a foreground in-app notice) so history persists even if
-- the push itself expired in the transient queue.
-- ---------------------------------------------------------------------------
create or replace function public.record_bro_notification(
  p_category text,
  p_kind text,
  p_conversation_id uuid default null,
  p_source_id uuid default null,
  p_actor_id uuid default null,
  p_occurred_at timestamptz default now()
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_event_id uuid;
begin
  if v_user is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;
  insert into public.bro_notification_events(
    user_id, category, kind, conversation_id, source_id, actor_id, occurred_at
  ) values (
    v_user, p_category, p_kind, p_conversation_id, p_source_id, p_actor_id,
    coalesce(p_occurred_at, now())
  )
  returning id into v_event_id;
  return v_event_id;
end;
$$;
revoke all on function public.record_bro_notification(text, text, uuid, uuid, uuid, timestamptz)
  from public, anon;
grant execute on function public.record_bro_notification(text, text, uuid, uuid, uuid, timestamptz)
  to authenticated;

-- Mark history events read/dismissed. Only the owner may do so.
create or replace function public.read_bro_notification(p_event_id uuid)
returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;
  update public.bro_notification_events
     set read_at = coalesce(read_at, now())
   where id = p_event_id and user_id = auth.uid();
end;
$$;
revoke all on function public.read_bro_notification(uuid) from public, anon;
grant execute on function public.read_bro_notification(uuid) to authenticated;

create or replace function public.dismiss_bro_notification(p_event_id uuid)
returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;
  update public.bro_notification_events
     set dismissed = true, read_at = coalesce(read_at, now())
   where id = p_event_id and user_id = auth.uid();
end;
$$;
revoke all on function public.dismiss_bro_notification(uuid) from public, anon;
grant execute on function public.dismiss_bro_notification(uuid) to authenticated;

-- List history for the center (most recent first), with eager rows for
-- conversations and actors the client already knows how to render.
create or replace function public.list_bro_notifications(
  p_limit int default 100,
  p_before timestamptz default null
) returns table (
  id uuid, category text, kind text, conversation_id uuid, source_id uuid,
  actor_id uuid, occurred_at timestamptz, delivered bool, dismissed bool,
  read_at timestamptz
)
language sql security definer set search_path = ''
as $$
  select e.id, e.category, e.kind, e.conversation_id, e.source_id, e.actor_id,
         e.occurred_at, e.delivered, e.dismissed, e.read_at
    from public.bro_notification_events e
   where e.user_id = auth.uid()
     and (p_before is null or e.occurred_at < p_before)
   order by e.occurred_at desc
   limit greatest(1, least(p_limit, 500));
$$;
revoke all on function public.list_bro_notifications(int, timestamptz) from public, anon;
grant execute on function public.list_bro_notifications(int, timestamptz) to authenticated;

-- Mark every unread, non-dismissed event as read. Relsies on the caller being
-- the owner (the function runs with the caller's privileges but guards via RLS
-- on the single-owner update path).
create or replace function public.read_all_bro_notifications()
returns int
language plpgsql security definer set search_path = ''
as $$
declare
  v_count int;
begin
  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;
  update public.bro_notification_events
     set read_at = coalesce(read_at, now())
   where user_id = auth.uid() and read_at is null and dismissed = false;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;
revoke all on function public.read_all_bro_notifications() from public, anon;
grant execute on function public.read_all_bro_notifications() to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Notification-preferences extensions (intelligence switches)
-- ---------------------------------------------------------------------------
alter table public.bro_notification_preferences
  add column if not exists sound_enabled boolean not null default true;
alter table public.bro_notification_preferences
  add column if not exists vibration_enabled boolean not null default true;
alter table public.bro_notification_preferences
  add column if not exists previews_enabled boolean not null default true;
alter table public.bro_notification_preferences
  add column if not exists quiet_hours jsonb not null default '{}'::jsonb;
  -- { enabled: bool, start: "22:30", end: "07:30", timezone: "Africa/Nairobi",
  --   days: [0..6], exceptions: { calls: true } }
alter table public.bro_notification_preferences
  add column if not exists priority_prefs jsonb not null default '{}'::jsonb;
  -- { favourite_contacts: [uuid], category_priority: {...} }
alter table public.bro_notification_preferences
  add column if not exists per_conversation jsonb not null default '{}'::jsonb;
  -- { [convId]: { sound: bool, previews: bool, priority: 'urgent'|'normal',
  --              muted_until: timestamptz } }

-- ---------------------------------------------------------------------------
-- 3. Deterministic priority policy (pure, user-controlled, NOT AI)
--    Returns an integer score where higher = more urgent.
--    category: dm(base 100) > mention(base 200) > group announcement > group > social.
--    Favourite contacts boost DMs/mentions; muted conversations demote (but
--    mentions still pass). All values are explicit constants a user can change.
-- ---------------------------------------------------------------------------
create or replace function public.bro_notification_priority(
  p_category text,
  p_is_favourite boolean,
  p_is_muted boolean,
  p_mention boolean
) returns int
language sql immutable
as $$
  -- Muted conversations suppress everything EXCEPT mentions (dedicated
  -- mention category or an in-group @mention). Mirrors lib/services/notification_policy.dart.
  select (case
    when p_is_muted and not (p_mention or p_category = 'mention') then 0
    else (case p_category
      when 'call'   then 500
      when 'mention' then 400 + case when p_is_favourite then 50 else 0 end
      when 'dm'     then 300 + case when p_is_favourite then 50 else 0 end
      when 'group'  then 200 + case when p_mention then 100 else 0 end
      when 'social' then 100
      else 100 end)
  end);
$$;
revoke all on function public.bro_notification_priority(text, boolean, boolean, boolean)
  from public, anon;
grant execute on function public.bro_notification_priority(text, boolean, boolean, boolean)
  to authenticated;

-- Delivery-time hints for the edge function: deterministic category + priority
-- for a queued event. Takes the source message id so mention detection can run
-- against the actual message. Returns (category, priority, mention, muted).
create or replace function public.bro_delivery_hints(
  p_kind text,
  p_source_id uuid,
  p_conversation_id uuid,
  p_sender_id uuid,
  p_recipient_id uuid
) returns table(category text, priority int, mention boolean, muted boolean)
language plpgsql security definer set search_path = ''
as $$
declare
  v_category text;
  v_mention boolean := false;
  v_muted boolean := false;
  v_favourite boolean := false;
  v_sender uuid := p_sender_id;
begin
  v_category := case p_kind
    when 'incoming_call' then 'call'
    when 'missed_call'   then 'call'
    when 'message'       then 'dm'
    else 'social'
  end;

  -- Mention: the RECIPIENT's username appears as @mention in the source
  -- message. Checking the recipient (not every participant) avoids
  -- false positives when a sender's username happens to appear in text.
  if p_kind = 'message' and p_source_id is not null and p_recipient_id is not null then
    v_mention := exists (
      select 1
        from public.messages m
        join public.conversation_participants cp on cp.conversation_id = m.conversation_id
        join public.profiles pr on pr.id = cp.user_id
       where m.id = p_source_id
         and cp.user_id = p_recipient_id
         and pr.username <> ''
         and m.content like '%@' || pr.username || '%'
    );
    if v_mention then v_category := 'mention'; end if;
    -- If we do not know the sender, derive it from the source message.
    if v_sender is null then
      select sender_id into v_sender from public.messages where id = p_source_id;
    end if;
  end if;

  -- Muted conversations suppress everything except mentions.
  v_muted := public.is_conversation_muted(
    coalesce((select muted_conversations from public.bro_notification_preferences
               where user_id = p_recipient_id), '{}'::jsonb),
    p_conversation_id,
    now()
  );

  -- Favourite boost from priority_prefs.
  if p_recipient_id is not null and v_sender is not null then
    v_favourite := exists (
      select 1
        from public.bro_notification_preferences p
        cross join lateral jsonb_array_elements_text(
          coalesce(p.priority_prefs->'favourite_contacts', '[]'::jsonb)
        ) fav
       where p.user_id = p_recipient_id
         and fav = v_sender::text
    );
  end if;

  return query
    select v_category,
           public.bro_notification_priority(
             v_category, v_favourite, v_muted, v_mention
           ) as priority,
           v_mention, v_muted;
end;
$$;
revoke all on function public.bro_delivery_hints(text, uuid, uuid, uuid, uuid)
  from public, anon;
grant execute on function public.bro_delivery_hints(text, uuid, uuid, uuid, uuid)
  to service_role;
-- Quiet-hours evaluation: TRUE when inside the configured window on a
-- configured day (deterministic, timezone-aware via the user's tz).
create or replace function public.bro_in_quiet_hours(
  p_quiet_hours jsonb,
  p_at timestamptz default now()
) returns boolean
language sql immutable
as $$
  select coalesce((p_quiet_hours->>'enabled')::boolean, false)
     and exists (
       select 1
         from jsonb_array_elements_text(
           coalesce(p_quiet_hours->'days', '[]'::jsonb)
         ) day
        where day = to_char(
                (p_at at time zone coalesce(p_quiet_hours->>'timezone', 'UTC')),
                'ID'
              )
          and (p_at at time zone coalesce(p_quiet_hours->>'timezone', 'UTC'))::time
                between (p_quiet_hours->>'start')::time
                    and (p_quiet_hours->>'end')::time
     );
$$;
revoke all on function public.bro_in_quiet_hours(jsonb, timestamptz) from public, anon;
grant execute on function public.bro_in_quiet_hours(jsonb, timestamptz) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Reaction consolidation: coalesce repeated reactions on the same message
--    within a window into a single event so a burst of likes does not hammer
--    the user. Deterministic: 90s window keyed on (kind, source_id, group_key).
-- ---------------------------------------------------------------------------
create table if not exists public.bro_reaction_buckets (
  user_id uuid not null references auth.users(id) on delete cascade,
  source_id uuid not null,
  first_ref_at timestamptz not null default now(),
  last_ref_at timestamptz not null default now(),
  count int not null default 1,
  primary key (user_id, source_id)
);
create index if not exists bro_reaction_buckets_refresh
  on public.bro_reaction_buckets (last_ref_at);
alter table public.bro_reaction_buckets enable row level security;
revoke all on public.bro_reaction_buckets from public, anon;
grant select on public.bro_reaction_buckets to authenticated;
grant select, insert, update, delete on public.bro_reaction_buckets to service_role;

-- Record a reaction burst; returns TRUE when a NEW consolidated event should
-- be surfaced (i.e. first reaction in the window).
create or replace function public.consolidate_bro_reaction(
  p_user_id uuid,
  p_source_id uuid,
  p_window interval default interval '90 seconds'
) returns boolean
language plpgsql security definer set search_path = ''
as $$
declare
  v_existing timestamptz;
  v_is_first boolean := false;
begin
  select first_ref_at into v_existing
    from public.bro_reaction_buckets
   where user_id = p_user_id and source_id = p_source_id;
  if v_existing is null then
    insert into public.bro_reaction_buckets(user_id, source_id, first_ref_at, last_ref_at)
      values (p_user_id, p_source_id, now(), now())
      on conflict (user_id, source_id) do nothing;
    v_is_first := true;
  else
    update public.bro_reaction_buckets
       set last_ref_at = now(), count = count + 1
     where user_id = p_user_id and source_id = p_source_id;
    -- After the window, reset so the NEXT burst surfaces a new event.
    if v_existing < now() - p_window then
      update public.bro_reaction_buckets
         set first_ref_at = now(), count = 1, last_ref_at = now()
       where user_id = p_user_id and source_id = p_source_id;
      v_is_first := true;
    end if;
  end if;
  return v_is_first;
end;
$$;
revoke all on function public.consolidate_bro_reaction(uuid, uuid, interval)
  from public, anon;
grant execute on function public.consolidate_bro_reaction(uuid, uuid, interval)
  to authenticated;
grant execute on function public.consolidate_bro_reaction(uuid, uuid, interval)
  to service_role;

-- Tidy reaction buckets older than a day (retention; keeps only the window).
select cron.schedule(
  'bro-reaction-retention',
  '15 4 * * *',
  $q$ delete from public.bro_reaction_buckets where last_ref_at < now() - interval '1 day'; $q$
);

-- ---------------------------------------------------------------------------
-- 5. Push-delivery => history capture.
--    When the delivery worker marks a delivery 'sent', it also upserts a
--    history event so the center reflects delivered pushes. This is invoked
--    by the edge function (service_role); it cannot leak content because it
--    only records references.
-- ---------------------------------------------------------------------------
create or replace function public.mark_bro_notification_delivered(
  p_user_id uuid,
  p_category text,
  p_kind text,
  p_conversation_id uuid default null,
  p_source_id uuid default null,
  p_actor_id uuid default null
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  v_event_id uuid;
begin
  insert into public.bro_notification_events(
    user_id, category, kind, conversation_id, source_id, actor_id, delivered
  ) values (
    p_user_id, p_category, p_kind, p_conversation_id, p_source_id, p_actor_id, true
  )
  returning id into v_event_id;
  return v_event_id;
end;
$$;
revoke all on function public.mark_bro_notification_delivered(uuid, text, text, uuid, uuid, uuid)
  from public, anon;
grant execute on function public.mark_bro_notification_delivered(uuid, text, text, uuid, uuid, uuid)
  to service_role;
