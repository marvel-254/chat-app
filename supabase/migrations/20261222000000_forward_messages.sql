-- ============================================================
-- Forward messages between chats
-- ============================================================

-- -----------------------------------------------------------------
-- forward_from_id: reference to the original message
-- -----------------------------------------------------------------
alter table public.messages
  add column if not exists forward_from_id uuid references public.messages(id) on delete set null;

create index if not exists messages_forward_from_id_idx
  on public.messages (forward_from_id);

-- -----------------------------------------------------------------
-- RPC: forward_message - copy a message to a target conversation
-- -----------------------------------------------------------------
create or replace function public.forward_message(
  p_message_id uuid,
  p_target_conversation_id uuid,
  p_sender_id uuid default auth.uid()
) returns uuid language plpgsql security definer as $$
declare
  v_source record;
  v_target_conv record;
  v_new_message_id uuid;
  v_sender uuid := p_sender_id;
begin
  -- Get the source message
  select m.*, cp1.user_id as src_participant
  into v_source
  from public.messages m
  join public.conversation_participants cp1 on cp1.conversation_id = m.conversation_id
  where m.id = p_message_id
    and cp1.user_id = v_sender
  limit 1;

  if not found then
    raise exception 'Source message not found or user not a participant';
  end if;

  -- Verify sender is participant in target conversation
  if not exists (
    select 1 from public.conversation_participants
    where conversation_id = p_target_conversation_id and user_id = v_sender
  ) then
    raise exception 'User is not a participant of the target conversation';
  end if;

  -- Check if target is same as source (no-op or allow with warning)
  if v_source.conversation_id = p_target_conversation_id then
    raise exception 'Cannot forward to the same conversation';
  end if;

  -- Copy the message with forward_from_id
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
    v_source.content_format,
    null, -- don't forward reply chain
    p_message_id,
    v_source.expires_at,
    now()
  ) returning id into v_new_message_id;

  -- If message has attachments/reactions/polls, they are content-encoded
  -- and will be displayed correctly via content_format handling.

  -- Return the new message id
  return v_new_message_id;
end;
$$;
