-- ============================================================
-- Server-side message expiry enforcement
-- Sets expires_at automatically on message insert based on
-- conversation.message_expiry setting
-- ============================================================

-- Function to apply conversation's default message expiry to new messages
create or replace function public.apply_message_expiry_on_insert()
returns trigger language plpgsql
security definer
set search_path = ''
as $$
declare
  conv_expiry interval;
begin
  -- Only set expires_at if not explicitly provided and conversation has expiry
  if new.expires_at is null then
    select c.message_expiry into conv_expiry
    from public.conversations c
    where c.id = new.conversation_id;
    
    if conv_expiry is not null and conv_expiry > interval '0' then
      new.expires_at := now() + conv_expiry;
    end if;
  end if;
  
  return new;
end;
$$;

-- Trigger on messages table to set expires_at before insert
drop trigger if exists apply_message_expiry_on_insert on public.messages;
create trigger apply_message_expiry_on_insert
  before insert on public.messages
  for each row
  execute function public.apply_message_expiry_on_insert();

-- Defense in depth: RLS policy to prevent reading expired messages
-- (Client already filters, but this adds server-side protection)
drop policy if exists "Participants read non-expired messages" on public.messages;
create policy "Participants read non-expired messages" on public.messages
  for select using (
    exists (
      select 1 from public.conversation_participants cp
      where cp.conversation_id = messages.conversation_id
        and cp.user_id = auth.uid()
    )
    and (messages.expires_at is null or messages.expires_at > now())
  );