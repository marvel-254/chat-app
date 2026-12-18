-- Per-conversation push mutes. Mutes live in notification preferences so the
-- delivery view can filter them without adding another queue table.

alter table public.bro_notification_preferences
  add column if not exists muted_conversations jsonb not null default '{}'::jsonb;
alter table public.bro_notification_preferences
  add column if not exists updated_at timestamptz not null default now();

create or replace function public.is_conversation_muted(
  p_muted jsonb,
  p_conversation_id uuid,
  p_now timestamptz
) returns boolean
language sql immutable
as $$
  select exists (
    select 1
      from jsonb_each(coalesce(p_muted, '{}'::jsonb)) entry
     where entry.key = p_conversation_id::text
       and (
         entry.value->>'until' is null
         or (entry.value->>'until')::timestamptz > p_now
       )
  );
$$;
revoke all on function public.is_conversation_muted(jsonb, uuid, timestamptz)
  from public, anon, authenticated;
grant execute on function public.is_conversation_muted(jsonb, uuid, timestamptz)
  to authenticated;

create or replace function public.set_conversation_mute(
  p_conversation_id uuid,
  p_until timestamptz default null
) returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_muted jsonb;
begin
  if v_user is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;
  if p_conversation_id is null then
    raise exception 'conversation is required' using errcode = '22023';
  end if;

  insert into public.bro_notification_preferences(user_id)
    values (v_user)
    on conflict (user_id) do nothing;

  select coalesce(muted_conversations, '{}'::jsonb)
    into v_muted
    from public.bro_notification_preferences
   where user_id = v_user
     for update;

  if p_until is null then
    v_muted := v_muted - p_conversation_id::text;
  else
    v_muted := v_muted || jsonb_build_object(
      p_conversation_id::text,
      jsonb_build_object('until', p_until)
    );
  end if;

  update public.bro_notification_preferences
     set muted_conversations = v_muted, updated_at = now()
   where user_id = v_user;
end;
$$;
revoke all on function public.set_conversation_mute(uuid, timestamptz)
  from public, anon;
grant execute on function public.set_conversation_mute(uuid, timestamptz)
  to authenticated;

create or replace view public.bro_eligible_push as
select e.kind, e.source_id, e.event_day, e.conversation_id, e.expires_at,
      d.id device_id, d.user_id, d.token, d.platform
    from public.bro_push_events e
    join public.conversation_participants cp on cp.conversation_id = e.conversation_id
    join public.bro_push_devices d on d.user_id = cp.user_id
    left join public.bro_notification_preferences p on p.user_id = d.user_id
    where e.expires_at > now() and d.refreshed_at > now() - interval '45 days'
      and case when e.kind in ('incoming_call','missed_call') then coalesce(p.calls,true) else coalesce(p.messages,true) end
      and d.user_id is distinct from e.sender_id
      and (
        e.kind <> 'message'
        or not public.is_conversation_muted(
          coalesce(p.muted_conversations, '{}'::jsonb),
          e.conversation_id,
          now()
        )
        or exists (
          select 1
            from public.messages m
            join public.conversation_participants cp
              on cp.conversation_id = e.conversation_id
             and cp.user_id = d.user_id
            join public.profiles p on p.id = cp.user_id
           where m.id = e.source_id
             and m.conversation_id = e.conversation_id
             and p.username <> ''
             and m.content like '%@' || p.username || '%'
        )
      )
      and (e.recipient_id is null or e.recipient_id = d.user_id)
      and not exists (select 1 from public.blocked_users b where (b.blocker_id,b.blocked_id)
        in ((e.sender_id,d.user_id),(d.user_id,e.sender_id)))
      and (e.kind <> 'message' or exists (select 1 from public.messages m where m.id = e.source_id
        and m.conversation_id = e.conversation_id))
      and (e.kind not in ('incoming_call','missed_call') or exists (
        select 1 from public.call_sessions c where c.id = e.source_id
          and ((e.kind = 'incoming_call' and c.status = 'ringing' and c.expires_at > now())
            or (e.kind = 'missed_call' and c.status = 'missed'))
          and not exists (select 1 from public.call_history_hidden h where h.call_id = c.id and h.user_id = d.user_id)));
revoke all on public.bro_eligible_push from public, anon, authenticated;
