-- Secure typing indicator channel tokens
-- Generates unguessable channel names per conversation per user
-- Prevents channel enumeration and unauthorized typing status access

-- 1. Create a function to generate/get typing channel token for a conversation
-- Uses HMAC with a server-side secret to create unguessable tokens
create or replace function public.get_typing_channel_token(p_conversation_id uuid)
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_token text;
  v_secret text;
begin
  -- Verify participation
  if not exists (
    select 1 from public.conversation_participants
    where conversation_id = p_conversation_id and user_id = auth.uid()
  ) then
    raise exception using errcode = '42501', message = 'Not a participant';
  end if;

  -- Get the HMAC secret from app settings (configured in Supabase dashboard)
  -- Fallback to a deterministic but secret-derived value if not set
  v_secret := current_setting('app.typing_hmac_secret', true);
  if v_secret is null or v_secret = '' then
    -- Derive from a combination of conversation and user for deterministic but unguessable token
    -- In production, set app.typing_hmac_secret in Supabase vault/settings
    v_secret := 'typing-secret-' || current_setting('app.jwt_secret', true);
  end if;

  -- Generate HMAC-SHA256 token: conversation_id:user_id signed with secret
  v_token := encode(
    hmac(
      (p_conversation_id || ':' || auth.uid())::bytea,
      v_secret::bytea,
      'sha256'
    ),
    'hex'
  );

  return v_token;
end;
$$;

grant execute on function public.get_typing_channel_token(uuid) to authenticated;

-- 2. Add a function to verify a typing token (for server-side validation if needed)
create or replace function public.verify_typing_channel_token(
  p_conversation_id uuid,
  p_token text
)
returns boolean
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_expected_token text;
begin
  -- Only verifiable by the token owner (participant)
  if not exists (
    select 1 from public.conversation_participants
    where conversation_id = p_conversation_id and user_id = auth.uid()
  ) then
    return false;
  end if;

  v_expected_token := public.get_typing_channel_token(p_conversation_id);
  return v_expected_token = p_token;
end;
$$;

grant execute on function public.verify_typing_channel_token(uuid, text) to authenticated;

-- 3. Optional: Add a setting for the HMAC secret (run once in Supabase SQL editor)
-- ALTER DATABASE postgres SET app.typing_hmac_secret = 'your-secure-random-secret-here';
-- Note: This should be set via Supabase Dashboard -> Database -> Settings -> Custom Config