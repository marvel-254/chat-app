-- Harden message forwarding.
--
-- The original RPC accepted p_sender_id from the caller, which let a client
-- forward a message as somebody else. Resolve the sender exclusively from the
-- authenticated session, validate both conversations, honor blocks, and
-- re-create the function with a pinned search_path and explicit grants.

drop function if exists public.forward_message(uuid, uuid, uuid);

create or replace function public.forward_message(
  p_message_id uuid,
  p_target_conversation_id uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_sender uuid := auth.uid();
  v_source public.messages%rowtype;
  v_new_message_id uuid;
  v_forward_expiry timestamptz;
begin
  if v_sender is null then
    raise exception 'Not authenticated' using errcode = '42501';
  end if;

  select m.*
    into v_source
    from public.messages m
    join public.conversation_participants cp
      on cp.conversation_id = m.conversation_id
     and cp.user_id = v_sender
   where m.id = p_message_id
   limit 1;

  if not found then
    raise exception 'Source message not found or user not a participant'
      using errcode = 'P0002';
  end if;

  if not exists (
    select 1
      from public.conversation_participants
     where conversation_id = p_target_conversation_id
       and user_id = v_sender
  ) then
    raise exception 'User is not a participant of the target conversation'
      using errcode = '42501';
  end if;

  if v_source.conversation_id = p_target_conversation_id then
    raise exception 'Cannot forward to the same conversation'
      using errcode = '22023';
  end if;

  if exists (
    select 1
      from public.conversation_participants cp
      join public.blocked_users b
        on (b.blocker_id = v_sender and b.blocked_id = cp.user_id)
        or (b.blocked_id = v_sender and b.blocker_id = cp.user_id)
     where cp.conversation_id = p_target_conversation_id
       and cp.user_id <> v_sender
  ) then
    raise exception 'Cannot forward to this conversation'
      using errcode = '42501';
  end if;

  if btrim(coalesce(v_source.content, '')) = ''
     or char_length(v_source.content) > 4000 then
    raise exception 'Source message is not valid for forwarding'
      using errcode = '22023';
  end if;

  -- Preserve an ephemeral message's lifetime relative to when it was sent,
  -- starting fresh at the moment it is forwarded.
  if v_source.expires_at is not null then
    v_forward_expiry := now() + greatest(
      v_source.expires_at - v_source.created_at,
      interval '1 minute'
    );
  end if;

  insert into public.messages (
    conversation_id,
    sender_id,
    content,
    content_format,
    reply_to_id,
    forward_from_id,
    expires_at,
    created_at
  )
  values (
    p_target_conversation_id,
    v_sender,
    v_source.content,
    coalesce(v_source.content_format, 'legacy_unversioned'),
    null,
    coalesce(v_source.forward_from_id, p_message_id),
    v_forward_expiry,
    now()
  )
  returning id into v_new_message_id;

  return v_new_message_id;
end;
$$;

revoke all on function public.forward_message(uuid, uuid)
  from public, anon;
grant execute on function public.forward_message(uuid, uuid)
  to authenticated;
