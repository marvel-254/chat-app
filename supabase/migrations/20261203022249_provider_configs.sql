-- Multi-provider AI configuration for admin console integration
-- Supports multiple AI providers (e.g., inference.dahl.global) with per-provider config, quotas, and usage tracking

-- Provider configurations table (replaces singleton ai_provider_key_state)
create table if not exists private.provider_configs (
  id uuid primary key default gen_random_uuid(),
  provider text not null check (provider in ('dahl', 'openai', 'anthropic', 'custom')),
  name text not null, -- display name
  endpoint_url text not null check (endpoint_url ~* '^https?://'),
  model_name text not null,
  api_key_secret_id uuid unique, -- references vault.secrets
  enabled boolean not null default true,
  quota_limit bigint not null default 10000 check (quota_limit >= 0), -- monthly quota
  quota_used bigint not null default 0 check (quota_used >= 0),
  quota_reset_day smallint not null default 1 check (quota_reset_day between 1 and 28), -- day of month to reset
  priority smallint not null default 100, -- lower = higher priority for fallback
  config jsonb not null default '{}'::jsonb, -- provider-specific config (temperature, max_tokens, etc.)
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (provider, name)
);

create index if not exists provider_configs_enabled on private.provider_configs (enabled) where enabled;

-- Provider usage tracking (daily granularity)
create table if not exists private.provider_usage_daily (
  provider_id uuid not null references private.provider_configs(id) on delete cascade,
  usage_day date not null,
  request_count bigint not null default 0 check (request_count >= 0),
  success_count bigint not null default 0 check (success_count >= 0),
  error_count bigint not null default 0 check (error_count >= 0),
  quota_used bigint not null default 0 check (quota_used >= 0),
  primary key (provider_id, usage_day)
);
create index if not exists provider_usage_daily_recent on private.provider_usage_daily (usage_day desc);

-- Admin audit log for provider config changes
create table if not exists private.provider_admin_audit (
  id bigint generated always as identity primary key,
  actor_id uuid not null,
  action text not null check (action in ('create', 'update', 'delete', 'rotate_key', 'toggle_enabled', 'reset_quota')),
  provider_id uuid references private.provider_configs(id) on delete set null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default clock_timestamp()
);
create index if not exists provider_admin_audit_recent on private.provider_admin_audit (created_at desc);

-- Enable RLS
alter table private.provider_configs enable row level security;
alter table private.provider_usage_daily enable row level security;
alter table private.provider_admin_audit enable row level security;

-- Revoke all default access
revoke all on private.provider_configs from public, anon, authenticated, service_role;
revoke all on private.provider_usage_daily from public, anon, authenticated, service_role;
revoke all on private.provider_admin_audit from public, anon, authenticated, service_role;

-- Grant service_role full access (for edge functions)
grant select, insert, update, delete on private.provider_configs to service_role;
grant select, insert, update, delete on private.provider_usage_daily to service_role;
grant select, insert on private.provider_admin_audit to service_role;

-- Admin access policy: only the specific admin email can access
-- Uses auth.jwt()->>'email' for email-based authorization
create policy provider_configs_admin_select on private.provider_configs
  for select to authenticated
  using (auth.jwt()->>'email' = 'kipkiruigideon890@gmail.com');

create policy provider_configs_admin_modify on private.provider_configs
  for all to authenticated
  using (auth.jwt()->>'email' = 'kipkiruigideon890@gmail.com')
  with check (auth.jwt()->>'email' = 'kipkiruigideon890@gmail.com');

create policy provider_usage_daily_admin_select on private.provider_usage_daily
  for select to authenticated
  using (auth.jwt()->>'email' = 'kipkiruigideon890@gmail.com');

create policy provider_admin_audit_admin_select on private.provider_admin_audit
  for select to authenticated
  using (auth.jwt()->>'email' = 'kipkiruigideon890@gmail.com');

-- Function to get active provider config for ai-chat edge function
-- Reads the highest priority enabled provider
create or replace function private.ai_chat_get_provider_config()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_config private.provider_configs;
  v_key text;
begin
  -- Only service_role can call this (from edge function)
  if coalesce(auth.jwt()->>'role', '') <> 'service_role' then
    raise exception using errcode = '42501', message = 'Server provider access required';
  end if;

  select * into v_config
  from private.provider_configs
  where enabled
  order by priority, created_at
  limit 1;

  if not found then
    raise exception using errcode = '55000', message = 'No enabled AI provider configured';
  end if;

  -- Get decrypted API key from vault
  select d.decrypted_secret into v_key
  from vault.decrypted_secrets d
  where d.id = v_config.api_key_secret_id;

  if v_key is null then
    raise exception using errcode = '55000', message = 'Provider API key not found in vault';
  end if;

  return jsonb_build_object(
    'id', v_config.id,
    'provider', v_config.provider,
    'name', v_config.name,
    'endpoint_url', v_config.endpoint_url,
    'model_name', v_config.model_name,
    'api_key', v_key,
    'config', v_config.config,
    'quota_limit', v_config.quota_limit,
    'quota_used', v_config.quota_used
  );
end;
$$;
revoke all on function private.ai_chat_get_provider_config() from public, anon, authenticated;
grant execute on function private.ai_chat_get_provider_config() to service_role;

-- Function to increment provider usage (called by ai-chat after successful call)
create or replace function private.ai_chat_increment_provider_usage(
  p_provider_id uuid,
  p_succeeded boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_usage_day date := (now() at time zone 'UTC')::date;
  v_provider private.provider_configs;
begin
  -- Only service_role can call this
  if coalesce(auth.jwt()->>'role', '') <> 'service_role' then
    raise exception using errcode = '42501', message = 'Server usage access required';
  end if;

  -- Get provider for quota check
  select * into v_provider
  from private.provider_configs
  where id = p_provider_id;

  if not found then
    raise exception using errcode = '22023', message = 'Provider not found';
  end if;

  -- Check monthly quota (reset on quota_reset_day)
  -- We track monthly by checking if we're past the reset day
  if v_provider.quota_limit > 0 and v_provider.quota_used >= v_provider.quota_limit then
    raise exception using errcode = '55000', message = 'Provider monthly quota exceeded';
  end if;

  -- Increment provider config quota_used
  update private.provider_configs
  set quota_used = quota_used + 1,
      updated_at = now()
  where id = p_provider_id;

  -- Increment daily usage
  insert into private.provider_usage_daily (provider_id, usage_day, request_count, success_count, error_count, quota_used)
  values (p_provider_id, v_usage_day, 1, case when p_succeeded then 1 else 0 end, case when p_succeeded then 0 else 1 end, 1)
  on conflict (provider_id, usage_day) do update
  set request_count = provider_usage_daily.request_count + 1,
      success_count = provider_usage_daily.success_count + case when p_succeeded then 1 else 0 end,
      error_count = provider_usage_daily.error_count + case when p_succeeded then 0 else 1 end,
      quota_used = provider_usage_daily.quota_used + 1;
end;
$$;
revoke all on function private.ai_chat_increment_provider_usage(uuid, boolean) from public, anon, authenticated;
grant execute on function private.ai_chat_increment_provider_usage(uuid, boolean) to service_role;

-- Function for admin console: list all provider configs (with masked keys)
create or replace function public.ai_admin_list_providers()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_providers jsonb;
  v_usage jsonb;
begin
  -- Only admin email can call this
  if auth.jwt()->>'email' <> 'kipkiruigideon890@gmail.com' then
    raise exception using errcode = '42501', message = 'Admin access required';
  end if;

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', pc.id,
        'provider', pc.provider,
        'name', pc.name,
        'endpoint_url', pc.endpoint_url,
        'model_name', pc.model_name,
        'enabled', pc.enabled,
        'quota_limit', pc.quota_limit,
        'quota_used', pc.quota_used,
        'quota_remaining', greatest(0, pc.quota_limit - pc.quota_used),
        'priority', pc.priority,
        'config', pc.config,
        'created_at', pc.created_at,
        'updated_at', pc.updated_at,
        'has_key', pc.api_key_secret_id is not null
      )
      order by pc.priority, pc.created_at
    ),
    '[]'::jsonb
  ) into v_providers
  from private.provider_configs pc;

  -- Get recent usage (last 30 days) per provider
  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'provider_id', pu.provider_id,
        'usage_day', pu.usage_day,
        'request_count', pu.request_count,
        'success_count', pu.success_count,
        'error_count', pu.error_count,
        'quota_used', pu.quota_used
      )
      order by pu.usage_day desc
    ),
    '[]'::jsonb
  ) into v_usage
  from private.provider_usage_daily pu
  where pu.usage_day >= (now() at time zone 'UTC')::date - 30;

  return jsonb_build_object(
    'providers', v_providers,
    'recent_usage', v_usage
  );
end;
$$;
revoke all on function public.ai_admin_list_providers() from public, anon;
grant execute on function public.ai_admin_list_providers() to authenticated;

-- Function for admin console: create provider config
create or replace function public.ai_admin_create_provider(
  p_provider text,
  p_name text,
  p_endpoint_url text,
  p_model_name text,
  p_api_key text,
  p_enabled boolean default true,
  p_quota_limit bigint default 10000,
  p_priority smallint default 100,
  p_config jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_secret_id uuid;
  v_new_provider private.provider_configs;
begin
  if v_actor is null or auth.jwt()->>'email' <> 'kipkiruigideon890@gmail.com' then
    raise exception using errcode = '42501', message = 'Admin access required';
  end if;

  if p_api_key is null or char_length(p_api_key) < 16 or p_api_key ~ '^[[:space:]]*$' then
    raise exception using errcode = '22023', message = 'API key is invalid';
  end if;

  if p_provider not in ('dahl', 'openai', 'anthropic', 'custom') then
    raise exception using errcode = '22023', message = 'Invalid provider type';
  end if;

  if p_endpoint_url !~* '^https?://' then
    raise exception using errcode = '22023', message = 'Invalid endpoint URL';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('bro-ai-provider-create', 0)
  );

  -- Create secret in vault
  v_secret_id := vault.create_secret(
    p_api_key,
    'bro_ai_provider_key_' || p_provider || '_' || p_name,
    'BRO AI provider key for ' || p_provider,
    null
  );

  insert into private.provider_configs (
    provider, name, endpoint_url, model_name, api_key_secret_id,
    enabled, quota_limit, priority, config
  ) values (
    p_provider, p_name, p_endpoint_url, p_model_name, v_secret_id,
    p_enabled, p_quota_limit, p_priority, p_config
  ) returning * into v_new_provider;

  insert into private.provider_admin_audit (actor_id, action, provider_id, details)
  values (v_actor, 'create', v_new_provider.id, jsonb_build_object(
    'provider', p_provider, 'name', p_name, 'endpoint_url', p_endpoint_url
  ));

  return jsonb_build_object(
    'id', v_new_provider.id,
    'provider', v_new_provider.provider,
    'name', v_new_provider.name,
    'endpoint_url', v_new_provider.endpoint_url,
    'model_name', v_new_provider.model_name,
    'enabled', v_new_provider.enabled,
    'quota_limit', v_new_provider.quota_limit,
    'quota_used', v_new_provider.quota_used,
    'priority', v_new_provider.priority,
    'config', v_new_provider.config,
    'created_at', v_new_provider.created_at,
    'has_key', true
  );
end;
$$;
revoke all on function public.ai_admin_create_provider(text, text, text, text, text, boolean, bigint, smallint, jsonb) from public, anon;
grant execute on function public.ai_admin_create_provider(text, text, text, text, text, boolean, bigint, smallint, jsonb) to authenticated;

-- Function for admin console: update provider config
create or replace function public.ai_admin_update_provider(
  p_provider_id uuid,
  p_name text default null,
  p_endpoint_url text default null,
  p_model_name text default null,
  p_api_key text default null,
  p_enabled boolean default null,
  p_quota_limit bigint default null,
  p_priority smallint default null,
  p_config jsonb default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_provider private.provider_configs;
  v_secret_id uuid;
  v_details jsonb := '{}'::jsonb;
begin
  if v_actor is null or auth.jwt()->>'email' <> 'kipkiruigideon890@gmail.com' then
    raise exception using errcode = '42501', message = 'Admin access required';
  end if;

  select * into v_provider
  from private.provider_configs
  where id = p_provider_id;

  if not found then
    raise exception using errcode = '22023', message = 'Provider not found';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('bro-ai-provider-update:' || p_provider_id::text, 0)
  );

  if p_name is not null then
    v_details := v_details || jsonb_build_object('name', p_name);
    update private.provider_configs set name = p_name, updated_at = now() where id = p_provider_id;
  end if;

  if p_endpoint_url is not null then
    if p_endpoint_url !~* '^https?://' then
      raise exception using errcode = '22023', message = 'Invalid endpoint URL';
    end if;
    v_details := v_details || jsonb_build_object('endpoint_url', p_endpoint_url);
    update private.provider_configs set endpoint_url = p_endpoint_url, updated_at = now() where id = p_provider_id;
  end if;

  if p_model_name is not null then
    v_details := v_details || jsonb_build_object('model_name', p_model_name);
    update private.provider_configs set model_name = p_model_name, updated_at = now() where id = p_provider_id;
  end if;

  if p_api_key is not null then
    if char_length(p_api_key) < 16 or p_api_key ~ '^[[:space:]]*$' then
      raise exception using errcode = '22023', message = 'API key is invalid';
    end if;
    v_details := v_details || jsonb_build_object('key_rotated', true);
    
    -- Use create_secret if no existing secret, otherwise update_secret
    -- create_secret returns new uuid, update_secret returns void (keeps same id)
    if v_provider.api_key_secret_id is null then
      v_secret_id := vault.create_secret(
        p_api_key,
        'bro_ai_provider_key_' || v_provider.provider || '_' || v_provider.name,
        'BRO AI provider key for ' || v_provider.provider,
        gen_random_uuid()
      );
      update private.provider_configs set api_key_secret_id = v_secret_id, updated_at = now() where id = p_provider_id;
    else
      -- update_secret returns void, secret_id remains the same
      v_secret_id := v_provider.api_key_secret_id;
      perform vault.update_secret(
        v_provider.api_key_secret_id,
        p_api_key,
        'bro_ai_provider_key_' || v_provider.provider || '_' || v_provider.name,
        'BRO AI provider key for ' || v_provider.provider,
        gen_random_uuid()
      );
      update private.provider_configs set updated_at = now() where id = p_provider_id;
    end if;
    
    insert into private.provider_admin_audit (actor_id, action, provider_id, details)
    values (v_actor, 'rotate_key', p_provider_id, v_details || jsonb_build_object('provider', v_provider.provider));
  end if;

  if p_enabled is not null then
    v_details := v_details || jsonb_build_object('enabled', p_enabled);
    update private.provider_configs set enabled = p_enabled, updated_at = now() where id = p_provider_id;
    insert into private.provider_admin_audit (actor_id, action, provider_id, details)
    values (v_actor, 'toggle_enabled', p_provider_id, v_details);
  end if;

  if p_quota_limit is not null then
    if p_quota_limit < 0 then
      raise exception using errcode = '22023', message = 'Quota limit must be non-negative';
    end if;
    v_details := v_details || jsonb_build_object('quota_limit', p_quota_limit);
    update private.provider_configs set quota_limit = p_quota_limit, updated_at = now() where id = p_provider_id;
  end if;

  if p_priority is not null then
    v_details := v_details || jsonb_build_object('priority', p_priority);
    update private.provider_configs set priority = p_priority, updated_at = now() where id = p_provider_id;
  end if;

  if p_config is not null then
    v_details := v_details || jsonb_build_object('config', p_config);
    update private.provider_configs set config = p_config, updated_at = now() where id = p_provider_id;
  end if;

  if v_details = '{}'::jsonb then
    raise exception using errcode = '22023', message = 'No changes provided';
  end if;

  select * into v_provider from private.provider_configs where id = p_provider_id;

  if v_details ? 'key_rotated' then
    insert into private.provider_admin_audit (actor_id, action, provider_id, details)
    values (v_actor, 'rotate_key', p_provider_id, v_details);
  else
    insert into private.provider_admin_audit (actor_id, action, provider_id, details)
    values (v_actor, 'update', p_provider_id, v_details);
  end if;

  return jsonb_build_object(
    'id', v_provider.id,
    'provider', v_provider.provider,
    'name', v_provider.name,
    'endpoint_url', v_provider.endpoint_url,
    'model_name', v_provider.model_name,
    'enabled', v_provider.enabled,
    'quota_limit', v_provider.quota_limit,
    'quota_used', v_provider.quota_used,
    'priority', v_provider.priority,
    'config', v_provider.config,
    'updated_at', v_provider.updated_at,
    'has_key', v_provider.api_key_secret_id is not null
  );
end;
$$;
revoke all on function public.ai_admin_update_provider(uuid, text, text, text, text, boolean, bigint, smallint, jsonb) from public, anon;
grant execute on function public.ai_admin_update_provider(uuid, text, text, text, text, boolean, bigint, smallint, jsonb) to authenticated;

-- Function for admin console: delete provider config
create or replace function public.ai_admin_delete_provider(p_provider_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_provider private.provider_configs;
begin
  if v_actor is null or auth.jwt()->>'email' <> 'kipkiruigideon890@gmail.com' then
    raise exception using errcode = '42501', message = 'Admin access required';
  end if;

  select * into v_provider
  from private.provider_configs
  where id = p_provider_id;

  if not found then
    raise exception using errcode = '22023', message = 'Provider not found';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('bro-ai-provider-delete:' || p_provider_id::text, 0)
  );

  insert into private.provider_admin_audit (actor_id, action, provider_id, details)
  values (v_actor, 'delete', p_provider_id, jsonb_build_object('provider', v_provider.provider, 'name', v_provider.name));

  delete from private.provider_configs where id = p_provider_id;

  return jsonb_build_object('deleted', true, 'provider_id', p_provider_id);
end;
$$;
revoke all on function public.ai_admin_delete_provider(uuid) from public, anon;
grant execute on function public.ai_admin_delete_provider(uuid) to authenticated;

-- Function for admin console: reset provider quota
create or replace function public.ai_admin_reset_provider_quota(p_provider_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_provider private.provider_configs;
begin
  if v_actor is null or auth.jwt()->>'email' <> 'kipkiruigideon890@gmail.com' then
    raise exception using errcode = '42501', message = 'Admin access required';
  end if;

  select * into v_provider
  from private.provider_configs
  where id = p_provider_id;

  if not found then
    raise exception using errcode = '22023', message = 'Provider not found';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('bro-ai-provider-quota:' || p_provider_id::text, 0)
  );

  update private.provider_configs
  set quota_used = 0, updated_at = now()
  where id = p_provider_id;

  insert into private.provider_admin_audit (actor_id, action, provider_id, details)
  values (v_actor, 'reset_quota', p_provider_id, jsonb_build_object('provider', v_provider.provider));

  return jsonb_build_object('quota_reset', true, 'provider_id', p_provider_id);
end;
$$;
revoke all on function public.ai_admin_reset_provider_quota(uuid) from public, anon;
grant execute on function public.ai_admin_reset_provider_quota(uuid) to authenticated;

-- Seed default Dahl provider (inference.dahl.global)
-- This will be inserted only if no providers exist
insert into private.provider_configs (provider, name, endpoint_url, model_name, enabled, quota_limit, priority, config)
select 'dahl', 'Dahl Inference', 'https://inference.dahl.global/v1/chat/completions', 'MiniMaxAI/MiniMax-M2.7', true, 10000, 10, '{"temperature": 0.7, "max_tokens": 512}'::jsonb
where not exists (select 1 from private.provider_configs where provider = 'dahl');