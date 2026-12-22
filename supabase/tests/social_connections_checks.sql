-- Behaviour checks for 20270101000000_social_connections_upgrade.sql.
--
-- Run against any database with the migration applied, as a role that can call
-- the public RPCs (auth.uid() is driven by request.jwt.claim.sub):
--   supabase db query --file supabase/tests/social_connections_checks.sql
-- or:
--   psql -U postgres -d <db> -f supabase/tests/social_connections_checks.sql
--
-- Uses fixed fixture UUIDs; safe to re-run on a scratch database.

-- 1. Schema surface
select 'is_private_in_view' as check_name,
       exists(select 1 from information_schema.columns
              where table_schema='public' and table_name='visible_profiles'
                and column_name='is_private') as ok;

select 'new_functions' as check_name,
       array_agg(p.proname order by p.proname) as functions_found
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.proname in (
  'set_social_follow','get_connection_follow_states','get_mutual_connections',
  'count_mutual_connections','get_shared_groups','count_shared_groups',
  'search_user_connections','count_user_connections',
  'get_incoming_follow_requests','get_outgoing_follow_requests');

-- 2. Fixture users (u1 viewer, u2 public target, u3 private target,
--    u4 mutual connection, u5 blocked user). Expected results:
--    follow_public=following, follow_private=requested, mutual_count=1,
--    shared_groups_count=1, batched_states has 3 rows (blocked user hidden),
--    connections_exclude_blocked=publicuser+mutualuser, counts following=2.
insert into auth.users(id) values
  ('11111111-1111-4111-8111-111111111111'),
  ('22222222-2222-4222-8222-222222222222'),
  ('33333333-3333-4333-8333-333333333333'),
  ('44444444-4444-4444-8444-444444444444'),
  ('55555555-5555-4555-8555-555555555555')
on conflict do nothing;

insert into public.profiles(id, username, display_name, is_private) values
  ('11111111-1111-4111-8111-111111111111','viewer','Viewer',false),
  ('22222222-2222-4222-8222-222222222222','publicuser','Public User',false),
  ('33333333-3333-4333-8333-333333333333','privateuser','Private User',true),
  ('44444444-4444-4444-8444-444444444444','mutualuser','Mutual User',false),
  ('55555555-5555-4555-8555-555555555555','blockeduser','Blocked User',false)
-- The local stack's profile-creation trigger may already have created rows;
-- upsert so the fixture values (especially is_private) are guaranteed.
on conflict (id) do update set
  username = excluded.username,
  display_name = excluded.display_name,
  is_private = excluded.is_private;

-- Viewer follows u2 and u4; u3 (private) also follows u4 -> u4 is mutual.
insert into public.user_follows(follower_id, followed_id) values
  ('11111111-1111-4111-8111-111111111111','22222222-2222-4222-8222-222222222222'),
  ('11111111-1111-4111-8111-111111111111','44444444-4444-4444-8444-444444444444'),
  ('33333333-3333-4333-8333-333333333333','44444444-4444-4444-8444-444444444444')
on conflict do nothing;

-- Shared group between viewer and private target.
insert into public.groups(id, name, description, owner_id) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Shared Crew','A private group',
   '11111111-1111-4111-8111-111111111111')
on conflict do nothing;
insert into public.group_members(group_id, user_id) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111'),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333')
on conflict do nothing;

-- Block viewer <-> u5
insert into public.blocked_users(blocker_id, blocked_id) values
  ('11111111-1111-4111-8111-111111111111','55555555-5555-4555-8555-555555555555')
on conflict do nothing;

-- Act as viewer
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);

select 'follow_public' as check_name,
       public.set_social_follow('22222222-2222-4222-8222-222222222222', true) as result;
select 'follow_private' as check_name,
       public.set_social_follow('33333333-3333-4333-8333-333333333333', true) as result;
select 'follow_states' as check_name,
       (select count(*) from public.user_follows where follower_id = auth.uid()) as approved_edges,
       (select count(*) from public.follow_requests where requester_id = auth.uid()) as pending_requests;

select 'mutual_count' as check_name,
       public.count_mutual_connections('33333333-3333-4333-8333-333333333333') as cnt;
select 'mutual_list' as check_name, username, is_follower, is_following
from public.get_mutual_connections('33333333-3333-4333-8333-333333333333');

select 'shared_groups_count' as check_name,
       public.count_shared_groups('33333333-3333-4333-8333-333333333333') as cnt;
select 'shared_groups' as check_name, name, member_count, my_role
from public.get_shared_groups('33333333-3333-4333-8333-333333333333');

select 'batched_states' as check_name, *
from public.get_connection_follow_states(
  '33333333-3333-4333-8333-333333333333',
  array['22222222-2222-4222-8222-222222222222'::uuid,
        '33333333-3333-4333-8333-333333333333'::uuid,
        '44444444-4444-4444-8444-444444444444'::uuid,
        '55555555-5555-4555-8555-555555555555'::uuid]);

select 'connections_exclude_blocked' as check_name, username
from public.search_user_connections('11111111-1111-4111-8111-111111111111','following','',30,0);

select 'counts' as check_name,
       public.count_user_connections('11111111-1111-4111-8111-111111111111','following') as following,
       public.count_user_connections('11111111-1111-4111-8111-111111111111','followers') as followers;
