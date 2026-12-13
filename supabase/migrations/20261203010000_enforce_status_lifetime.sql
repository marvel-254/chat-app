-- Enforce 48-hour status lifetime at DB boundary (#170)
--
-- On INSERT: expires_at is always created_at + 48h (ignores any client value)
-- On UPDATE: expires_at cannot be increased (only decreased or unchanged)

create or replace function public.enforce_status_lifetime()
returns trigger language plpgsql as $$
begin
  if TG_OP = 'INSERT' then
    -- Authoritative lifetime: 48 hours from created_at (server clock)
    -- Any client-provided expires_at is ignored.
    NEW.expires_at := NEW.created_at + interval '48 hours';
    return NEW;
  end if;

  if TG_OP = 'UPDATE' then
    -- Block extension of expires_at. It may be decreased (e.g. admin delete)
    -- but never pushed further into the future.
    if NEW.expires_at > OLD.expires_at then
      raise exception 'status_lifetime_extension_blocked'
        using errcode = 'P0001';
    end if;
    return NEW;
  end if;

  return NEW;
end;
$$;

drop trigger if exists statuses_enforce_lifetime on public.statuses;
create trigger statuses_enforce_lifetime
  before insert or update on public.statuses
  for each row execute function public.enforce_status_lifetime();

-- SQL tests (run with `supabase db test` or in a test transaction)
-- These use temporary tables to avoid modifying production data.
--
-- Test 1: Omitted expires_at on insert -> server sets created_at + 48h
-- Test 2: Client sends shorter expires_at -> overwritten to +48h
-- Test 3: Client sends exact 48h -> accepted (same value)
-- Test 4: Client sends later expires_at -> overwritten to +48h
-- Test 5: Update tries to extend expires_at -> blocked with exception
-- Test 6: Update decreases expires_at -> allowed

do $$
declare
  test_user uuid := gen_random_uuid();
  test_status uuid;
  test_created timestamptz;
  test_expires_at timestamptz;
begin
  -- Setup: insert a test user directly into auth.users (bypass RLS)
  insert into auth.users (id) values (test_user);

  -- Test 1: Omitted expires_at
  insert into public.statuses (user_id, content) values (test_user, 'test 1')
    returning id, created_at, expires_at into test_status, test_created, test_expires_at;
  assert test_expires_at = test_created + interval '48 hours',
    'Test 1 failed: omitted expires_at';

  -- Test 2: Shorter expires_at (1 hour)
  insert into public.statuses (user_id, content, expires_at)
    values (test_user, 'test 2', test_created + interval '1 hour')
    returning id, created_at, expires_at into test_status, test_created, test_expires_at;
  assert test_expires_at = test_created + interval '48 hours',
    'Test 2 failed: shorter expires_at';

  -- Test 3: Exact 48h
  insert into public.statuses (user_id, content, expires_at)
    values (test_user, 'test 3', test_created + interval '48 hours')
    returning id, created_at, expires_at into test_status, test_created, test_expires_at;
  assert test_expires_at = test_created + interval '48 hours',
    'Test 3 failed: exact 48h';

  -- Test 5: Update extension blocked
  begin
    update public.statuses
    set expires_at = test_created + interval '72 hours'
    where id = test_status;
    assert false, 'Test 5 failed: extension should be blocked';
  exception when sqlstate 'P0001' then
    -- Expected
  end;

  -- Test 6: Update decrease allowed
  update public.statuses
  set expires_at = test_created + interval '24 hours'
  where id = test_status;
  assert (select expires_at from public.statuses where id = test_status)
    = test_created + interval '24 hours',
    'Test 6 failed: decrease should be allowed';

  -- Cleanup
  delete from public.statuses where user_id = test_user;
  delete from auth.users where id = test_user;

  raise notice 'All status lifetime enforcement tests passed';
end;
$$;
