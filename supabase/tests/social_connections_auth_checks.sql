-- Authorization checks for 20270101000000_social_connections_upgrade.sql.
-- Run after social_connections_checks.sql on the same scratch database.
-- Expected: blocked follow raises 'relationship blocked'; duplicate follow is
-- idempotent (1 edge); incoming-request search matches/misses correctly;
-- blocked pair sees zero mutual connections and zero shared groups.
--
-- Note: approve_follow_request comes from 20261206000000_follow_privacy_model.sql
-- (not part of the social upgrade) and is exercised in a separate file below.

-- blocked target cannot be followed
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
select public.set_social_follow('55555555-5555-4555-8555-555555555555', true);

-- duplicate follow is idempotent
select public.set_social_follow('22222222-2222-4222-8222-222222222222', true);
select count(*) as edges_to_public from public.user_follows
 where follower_id='11111111-1111-4111-8111-111111111111'
   and followed_id='22222222-2222-4222-8222-222222222222';

-- private target approves the pending request
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',false);
select public.approve_follow_request(
  '33333333-3333-4333-8333-333333333333'::uuid, -- target
  '11111111-1111-4111-8111-111111111111'::uuid  -- requester
);
select count(*) as approved from public.user_follows
 where follower_id='11111111-1111-4111-8111-111111111111'
   and followed_id='33333333-3333-4333-8333-333333333333';
select count(*) as pending_left from public.follow_requests
 where requester_id='11111111-1111-4111-8111-111111111111';

-- incoming request search (private user u1 receives a request)
insert into public.follow_requests(requester_id,target_id) values
 ('22222222-2222-4222-8222-222222222222','11111111-1111-4111-8111-111111111111')
on conflict do nothing;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
select 'search_match' as check_name, count(*) as cnt from public.get_incoming_follow_requests(30,0,'pub');
select 'search_miss' as check_name, count(*) as cnt from public.get_incoming_follow_requests(30,0,'nobody');

-- blocked pair sees no mutual connections / shared groups
select set_config('request.jwt.claim.sub','55555555-5555-4555-8555-555555555555',false);
select 'blocked_mutual' as check_name,
       public.count_mutual_connections('11111111-1111-4111-8111-111111111111') as cnt;
select 'blocked_groups' as check_name,
       public.count_shared_groups('11111111-1111-4111-8111-111111111111') as cnt;
