create schema if not exists private;
revoke all on schema private from public, anon, authenticated, service_role;

create table private.ai_operator_allowlist (
  user_id uuid primary key references auth.users(id) on delete cascade,
  enabled boolean not null default true,
  created_at timestamptz not null default now()
);

create table private.ai_provider_key_state (
  singleton boolean primary key default true check (singleton),
  secret_id uuid not null unique,
  version bigint not null check (version > 0),
  rotated_at timestamptz not null,
  rotated_by uuid not null
);

create table private.ai_admin_audit (
  id bigint generated always as identity primary key,
  actor_id uuid not null,
  action text not null check (action = 'provider_key_rotated'),
  key_version bigint not null check (key_version > 0),
  created_at timestamptz not null default clock_timestamp()
);
create index ai_admin_audit_recent on private.ai_admin_audit (created_at desc);

alter table private.ai_operator_allowlist enable row level security;
alter table private.ai_provider_key_state enable row level security;
alter table private.ai_admin_audit enable row level security;
revoke all on all tables in schema private from public, anon, authenticated, service_role;

create or replace function public.is_ai_operator(p_require_aal2 boolean default false)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null
    and exists (
      select 1
      from private.ai_operator_allowlist o
      where o.user_id = auth.uid() and o.enabled
    )
    and (
      not coalesce(p_require_aal2, false)
      or coalesce(auth.jwt()->>'aal', '') = 'aal2'
    );
$$;
revoke all on function public.is_ai_operator(boolean) from public, anon;
grant execute on function public.is_ai_operator(boolean) to authenticated;

create or replace function public.ai_admin_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_state private.ai_provider_key_state;
  v_configured boolean;
  v_history jsonb;
begin
  if not public.is_ai_operator(false) then
    raise exception using errcode = '42501', message = 'Operator access required';
  end if;

  select * into v_state
  from private.ai_provider_key_state
  where singleton = true;
  v_configured := found;

  select coalesce(
    jsonb_agg(
      jsonb_build_object('version', history.key_version, 'rotatedAt', history.created_at)
      order by history.created_at desc
    ),
    '[]'::jsonb
  ) into v_history
  from (
    select key_version, created_at
    from private.ai_admin_audit
    where action = 'provider_key_rotated'
    order by created_at desc
    limit 10
  ) history;

  return jsonb_build_object(
    'provider', jsonb_build_object(
      'name', 'inference.dahl.global',
      'configured', v_configured,
      'activeVersion', case when v_configured then v_state.version else null end,
      'rotatedAt', case when v_configured then v_state.rotated_at else null end,
      'connectivity', 'not_checked'
    ),
    'rotationHistory', v_history
  );
end;
$$;
revoke all on function public.ai_admin_status() from public, anon;
grant execute on function public.ai_admin_status() to authenticated;

create or replace function public.ai_admin_rotate_key(p_new_key text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_state private.ai_provider_key_state;
  v_secret_id uuid;
  v_version bigint;
  v_rotated_at timestamptz := clock_timestamp();
begin
  if v_actor is null or not public.is_ai_operator(true) then
    raise exception using errcode = '42501', message = 'Operator MFA required';
  end if;
  if p_new_key is null
    or char_length(p_new_key) not between 16 and 4096
    or p_new_key ~ '^[[:space:]]*$' then
    raise exception using errcode = '22023', message = 'Provider key is invalid';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('bro-ai-provider-key', 0)
  );
  select * into v_state
  from private.ai_provider_key_state
  where singleton = true
  for update;

  if found then
    v_secret_id := v_state.secret_id;
    v_version := v_state.version + 1;
    perform vault.update_secret(
      v_secret_id,
      p_new_key,
      'bro_ai_provider_key',
      'BRO centrally managed inference provider key'
    );
    update private.ai_provider_key_state
    set version = v_version, rotated_at = v_rotated_at, rotated_by = v_actor
    where singleton = true;
  else
    v_version := 1;
    v_secret_id := vault.create_secret(
      p_new_key,
      'bro_ai_provider_key',
      'BRO centrally managed inference provider key'
    );
    insert into private.ai_provider_key_state
      (singleton, secret_id, version, rotated_at, rotated_by)
    values (true, v_secret_id, v_version, v_rotated_at, v_actor);
  end if;

  insert into private.ai_admin_audit (actor_id, action, key_version)
  values (v_actor, 'provider_key_rotated', v_version);

  return jsonb_build_object('version', v_version, 'rotatedAt', v_rotated_at);
end;
$$;
revoke all on function public.ai_admin_rotate_key(text) from public, anon;
grant execute on function public.ai_admin_rotate_key(text) to authenticated;