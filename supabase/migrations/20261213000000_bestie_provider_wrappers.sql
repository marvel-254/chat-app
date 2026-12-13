-- Bestie: expose provider/quota lookups to PostgREST and give reasoning models
-- enough output budget to produce a reply (not just reasoning tokens).
--
-- The ai-chat edge function runs as service_role and calls these through
-- PostgREST, which only exposes the public schema. The underlying implementations
-- live in private and require service_role, so thin public wrappers delegate.

-- 1. Resolve the active AI provider (endpoint, model, vault-backed key)
create or replace function public.ai_chat_get_provider_config()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if coalesce(auth.jwt()->>'role', '') <> 'service_role' then
    raise exception using errcode = '42501', message = 'Server provider access required';
  end if;
  return private.ai_chat_get_provider_config();
end;
$$;
revoke all on function public.ai_chat_get_provider_config() from public, anon, authenticated;
grant execute on function public.ai_chat_get_provider_config() to service_role;

-- 2. Current rate/conversation/daily quota for a user+conversation
create or replace function public.ai_chat_current_limits(
  p_user_id uuid,
  p_conversation_id uuid,
  p_now timestamptz default now()
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if coalesce(auth.jwt()->>'role', '') <> 'service_role' then
    raise exception using errcode = '42501', message = 'Server quota access required';
  end if;
  if p_user_id is null or p_conversation_id is null then
    raise exception using errcode = '22023', message = 'Invalid quota request';
  end if;
  return private.ai_chat_limits(p_user_id, p_conversation_id, p_now);
end;
$$;
revoke all on function public.ai_chat_current_limits(uuid, uuid, timestamptz)
  from public, anon, authenticated;
grant execute on function public.ai_chat_current_limits(uuid, uuid, timestamptz)
  to service_role;

-- 3. Reasoning models (e.g. zai-org/GLM-5.3-Flash) spend output tokens on
--    chain-of-thought. 512 was too small to ever yield visible content, which
--    surfaced as a generic provider_unavailable. Raise the budget so replies
--    actually come back. The hard ceiling stays within the edge handler's
--    validated range (max 4096 tokens / 16000 chars).
update private.ai_chat_policy
set max_output_tokens = 2048,
    max_output_characters = 8000
where singleton = true and enabled;
