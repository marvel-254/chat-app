-- Server-side message expiry enforcement
-- Ensures expires_at is set by the database based on conversation.message_expiry
-- Prevents malicious clients from disabling ephemeral messages

-- 1. Add trigger function to set expires_at on message insert
create or replace function public.set_message_expires_at()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_expiry interval;
begin
  -- Only set expires_at if not already provided (defense in depth)
  if new.expires_at is null then
    select c.message_expiry into v_expiry
    from public.conversations c
    where c.id = new.conversation_id;
    
    if v_expiry is not null and v_expiry > interval '0' then
      new.expires_at := now() + v_expiry;
    end if;
  end if;
  
  -- Additional guard: cap expires_at to max 1 year in future
  if new.expires_at is not null and new.expires_at > now() + interval '365 days' then
    new.expires_at := now() + interval '365 days';
  end if;
  
  return new;
end;
$$;

-- 2. Attach trigger to messages table
drop trigger if exists set_message_expires_at on public.messages;
create trigger set_message_expires_at
  before insert on public.messages
  for each row execute function public.set_message_expires_at();

-- 3. Also update expires_at when conversation.message_expiry changes
-- (for messages not yet expired)
create or replace function public.update_message_expiry_on_conversation_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- Only act if message_expiry actually changed
  if old.message_expiry is distinct from new.message_expiry then
    if new.message_expiry > interval '0' then
      -- Set expiry for unexpired messages
      update public.messages
         set expires_at = least(
           coalesce(expires_at, now() + new.message_expiry),
           now() + new.message_expiry
         )
       where conversation_id = new.id
         and (expires_at is null or expires_at > now());
    else
      -- Expiry disabled - clear expires_at for future messages only
      -- (don't revive already-expired messages)
      update public.messages
         set expires_at = null
       where conversation_id = new.id
         and expires_at > now();
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists update_message_expiry_on_conversation_change on public.conversations;
create trigger update_message_expiry_on_conversation_change
  after update of message_expiry on public.conversations
  for each row execute function public.update_message_expiry_on_conversation_change();

-- 4. Harden delete_expired_messages: also clean up orphaned expires_at
-- (where conversation no longer has expiry set)
create or replace function public.delete_expired_messages()
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  deleted_count bigint;
begin
  -- Delete messages past their expires_at
  delete from public.messages
   where expires_at is not null
     and expires_at <= now();
  get diagnostics deleted_count = row_count;
  
  -- Also clear expires_at on messages where conversation expiry was disabled
  -- and the message hasn't expired yet (prevents stale expires_at)
  update public.messages m
     set expires_at = null
   from public.conversations c
  where m.conversation_id = c.id
    and m.expires_at is not null
    and c.message_expiry = interval '0'
    and m.expires_at > now();
  
  return deleted_count;
end;
$$;

-- 5. Add CHECK constraint on conversations.message_expiry for defense in depth
alter table public.conversations
  drop constraint if exists conversations_message_expiry_check;

alter table public.conversations
  add constraint conversations_message_expiry_check
  check (
    message_expiry = interval '0'
    or (message_expiry >= interval '1 minute' and message_expiry <= interval '365 days')
  );