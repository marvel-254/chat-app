-- Validate scheduled messages when they enter the queue instead of waiting
-- until dispatch time to discover an invalid recipient, block, or reply.

create or replace function public.validate_scheduled_message()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_sender uuid := auth.uid();
begin
  -- Only browser/authenticated inserts carry a JWT. Trusted backend jobs may
  -- still seed rows without one.
  if v_sender is null then
    return new;
  end if;

  if new.sender_id is distinct from v_sender then
    raise exception 'sender must be the current user' using errcode = '42501';
  end if;

  if btrim(coalesce(new.content, '')) = '' then
    raise exception 'message cannot be empty' using errcode = '22023';
  end if;

  if char_length(new.content) > 4000 then
    raise exception 'message too long' using errcode = '22023';
  end if;

  if new.scheduled_at <= now() then
    raise exception 'scheduled time must be in the future'
      using errcode = '22023';
  end if;

  if not exists (
    select 1
      from public.conversation_participants cp
     where cp.conversation_id = new.conversation_id
       and cp.user_id = new.sender_id
  ) then
    raise exception 'sender is not a participant in this conversation'
      using errcode = '42501';
  end if;

  if exists (
    select 1
      from public.conversation_participants cp
      join public.blocked_users b
        on (b.blocker_id = new.sender_id and b.blocked_id = cp.user_id)
        or (b.blocked_id = new.sender_id and b.blocker_id = cp.user_id)
     where cp.conversation_id = new.conversation_id
       and cp.user_id <> new.sender_id
  ) then
    raise exception 'cannot message this user' using errcode = '42501';
  end if;

  if new.reply_to_id is not null and not exists (
    select 1
      from public.messages m
     where m.id = new.reply_to_id
       and m.conversation_id = new.conversation_id
  ) then
    raise exception 'reply must be in the same conversation'
      using errcode = '22023';
  end if;

  return new;
end;
$$;

drop trigger if exists validate_scheduled_message on public.scheduled_messages;
create trigger validate_scheduled_message
  before insert on public.scheduled_messages
  for each row execute function public.validate_scheduled_message();

revoke all on function public.validate_scheduled_message() from public, anon, authenticated;
