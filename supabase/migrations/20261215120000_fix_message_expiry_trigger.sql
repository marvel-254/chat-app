-- Fix: Make the DB expiry trigger always compute/clamp expires_at from the authoritative
-- conversation timer on every insert (not just when null).
-- Issue #150

-- 1. Update trigger function to always compute expires_at from conversation.message_expiry
create or replace function public.set_message_expires_at()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_expiry interval;
begin
  -- Always compute expires_at from the authoritative conversation timer
  -- (remove the 'if null' guard so client-provided expires_at is overridden)
  select c.message_expiry into v_expiry
  from public.conversations c
  where c.id = new.conversation_id;
  
  if v_expiry is not null and v_expiry > interval '0' then
    new.expires_at := now() + v_expiry;
  else
    new.expires_at := null;
  end if;
  
  -- Additional guard: cap expires_at to max 1 year in future
  if new.expires_at is not null and new.expires_at > now() + interval '365 days' then
    new.expires_at := now() + interval '365 days';
  end if;
  
  return new;
end;
$$;

-- 2. Add SQL tests for the trigger behavior
-- Test cases: null expiry, later-than-policy, valid expiry

-- Test helper: create a conversation with specific message_expiry
-- and insert a message, then check expires_at

-- We use the bro_fixture.sql harness pattern for tests
-- Run with: psql -f supabase/tests/message_expiry_trigger_test.sql
