import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const run = (sql) => db.exec(sql);
const rows = async (sql) => (await db.query(sql)).rows;
const id = (n) => `82000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const a = id(1), b = id(2), c = id(3), d = id(4), e = id(5);
const legacy = id(10), group = id(11), other = id(12);
const as = (role, uid = '') => run(
  `reset role; set role ${role}; select set_config('request.jwt.claim.sub','${uid}',false);`
);
// Inspect persistent state without granting clients access to the private
// request table. Restore the authenticated session afterward.
const serviceRows = async (sql) => {
  const session = (await rows(`select current_user as role,
    current_setting('request.jwt.claim.sub',true) as uid`))[0];
  await as('postgres');
  try {
    return await rows(sql);
  } finally {
    await as(session.role, session.uid ?? '');
  }
};

try {
  await run(`
    create role anon;
    create role authenticated;
    create role service_role bypassrls;
    grant authenticated, service_role to postgres;
    create schema auth;
    create table auth.users(id uuid primary key);
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
    $$;
    grant usage on schema auth to anon, authenticated, service_role;

    create table public.conversations(
      id uuid primary key default gen_random_uuid(),
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now(),
      message_expiry interval not null default interval '0',
      last_message_at timestamptz
    );
    create table public.profiles(
      id uuid primary key references auth.users on delete cascade,
      username text unique not null,
      display_name text,
      avatar_url text,
      photo_visibility text not null default 'everyone'
    );
    create table public.conversation_participants(
      conversation_id uuid references public.conversations on delete cascade,
      user_id uuid references public.profiles on delete cascade,
      joined_at timestamptz default now(),
      last_read_at timestamptz,
      draft text,
      read_receipts_enabled boolean,
      is_archived boolean not null default false,
      archived_at timestamptz,
      is_deleted boolean not null default false,
      deleted_at timestamptz,
      primary key(conversation_id,user_id)
    );
    create table public.conversation_participants_extra(
      conversation_id uuid, circle_id uuid
    );
    create table public.blocked_users(blocker_id uuid, blocked_id uuid);
    create table public.messages(
      id uuid primary key default gen_random_uuid(),
      conversation_id uuid references public.conversations on delete cascade,
      sender_id uuid references public.profiles on delete cascade,
      content text not null,
      content_format text not null default 'legacy_unversioned',
      created_at timestamptz not null default now(),
      read_at timestamptz,
      reply_to_id uuid,
      expires_at timestamptz,
      pinned_at timestamptz,
      edited_at timestamptz,
      original_content text,
      forward_from_id uuid
    );
    create table public.groups(
      id uuid primary key, name text, avatar_path text
    );
    create table public.group_conversations(
      group_id uuid references public.groups on delete cascade,
      conversation_id uuid references public.conversations on delete cascade,
      primary key(group_id,conversation_id)
    );
    create table public.conversation_locks(conversation_id uuid, user_id uuid);
    create table public.call_history(
      id uuid primary key, conversation_id uuid, user_id uuid,
      direction text, status text, started_at timestamptz
    );
    create table public.call_sessions(
      id uuid primary key,
      conversation_id uuid references public.conversations on delete cascade,
      caller_id uuid references auth.users on delete cascade,
      callee_id uuid references auth.users on delete cascade,
      video boolean not null,
      status text not null default 'ringing',
      started_at timestamptz not null default now(),
      connected_at timestamptz,
      ended_at timestamptz,
      expires_at timestamptz not null default (now() + interval '45 seconds')
    );
    create table public.bro_push_events(
      kind text not null,
      source_id uuid not null,
      event_day date not null default '1970-01-01',
      conversation_id uuid not null references public.conversations on delete cascade,
      sender_id uuid references auth.users on delete cascade,
      recipient_id uuid references auth.users on delete cascade,
      expires_at timestamptz not null,
      primary key(kind,source_id,event_day)
    );
    create table public.scheduled_messages(
      id uuid primary key default gen_random_uuid(),
      sender_id uuid not null references auth.users on delete cascade,
      conversation_id uuid not null references public.conversations on delete cascade,
      content text not null,
      reply_to_id uuid,
      scheduled_at timestamptz not null,
      created_at timestamptz not null default now(),
      attempts integer not null default 0,
      last_error text,
      next_attempt_at timestamptz not null default now()
    );
    create table public.rate_limit_config(
      limit_type text primary key, max_count int, window_sec int
    );
    insert into public.rate_limit_config values ('scheduled_message_per_minute',30,60);
    create table public.scheduled_message_rate_track(
      sender_id uuid, window_start timestamptz, msg_count int default 0,
      primary key(sender_id,window_start)
    );
    create function public.check_scheduled_message_rate(p_sender_id uuid)
      returns void language plpgsql security definer set search_path='' as $$
      begin return; end;
    $$;

    create schema vault;
    create table vault.decrypted_secrets(name text, decrypted_secret text);
    create schema net;
    create function net.http_post(url text, body jsonb, headers jsonb, timeout_milliseconds int)
      returns bigint language sql as $$ select 1::bigint $$;

    create function public.is_conversation_member(conv uuid)
      returns boolean language sql stable security definer set search_path='' as $$
      select exists(select 1 from public.conversation_participants cp
        where cp.conversation_id=conv and cp.user_id=auth.uid());
    $$;
    create function public.check_message_rate(p_sender_id uuid)
      returns void language plpgsql security definer set search_path='' as $$
      begin return; end;
    $$;
    -- These production-style definer entry points exercise the internal
    -- branch of guard_message_update without weakening direct client writes.
    create function public.pin_message(msg_id uuid, do_pin boolean)
      returns void language plpgsql security definer set search_path='' as $$
      begin
        if auth.uid() is null then raise exception 'unauthenticated call'; end if;
        if not exists (select 1 from public.conversation_participants cp
          where cp.conversation_id = (select conversation_id from public.messages where id = msg_id)
            and cp.user_id = auth.uid()) then
          raise exception 'not a participant';
        end if;
        if (select sender_id from public.messages where id = msg_id) <> auth.uid() then
          raise exception 'only the message author may pin this message';
        end if;
        update public.messages set pinned_at = case when do_pin then now() else null end
          where id = msg_id;
      end;
    $$;
    create function public.mark_messages_read(p_conversation_id uuid)
      returns void language plpgsql security definer set search_path='' as $$
      declare my_uid uuid := auth.uid();
      begin
        if my_uid is null or not exists (select 1 from public.conversation_participants cp
          where cp.conversation_id = p_conversation_id and cp.user_id = my_uid) then
          raise exception 'not a participant';
        end if;
        update public.messages set read_at = now()
          where conversation_id = p_conversation_id and sender_id <> my_uid
            and read_at is null;
        update public.conversation_participants set last_read_at = now()
          where conversation_id = p_conversation_id and user_id = my_uid;
      end;
    $$;
    create function public.update_message_expiry_on_conversation_change()
      returns trigger language plpgsql security definer set search_path='' as $$
      begin
        if old.message_expiry is distinct from new.message_expiry then
          if new.message_expiry > interval '0' then
            update public.messages set expires_at = least(
              coalesce(expires_at, now() + new.message_expiry),
              now() + new.message_expiry)
            where conversation_id = new.id
              and (expires_at is null or expires_at > now());
          else
            update public.messages set expires_at = null
            where conversation_id = new.id and expires_at > now();
          end if;
        end if;
        return new;
      end;
    $$;
    create trigger update_message_expiry_on_conversation_change
      after update of message_expiry on public.conversations
      for each row execute function public.update_message_expiry_on_conversation_change();
    create function public.bro_queue_push() returns trigger
      language plpgsql security definer set search_path='' as $$
      begin
        if tg_table_name = 'messages' then
          if new.sender_id is not null and new.conversation_id is not null then
            insert into public.bro_push_events(
              kind,source_id,conversation_id,sender_id,expires_at
            ) values ('message',new.id,new.conversation_id,new.sender_id,
              now() + interval '1 hour') on conflict do nothing;
          end if;
        elsif tg_table_name = 'call_sessions' then
          if tg_op = 'INSERT' and new.status = 'ringing' then
            insert into public.bro_push_events(
              kind,source_id,conversation_id,sender_id,recipient_id,expires_at
            ) values ('incoming_call',new.id,new.conversation_id,new.caller_id,
              new.callee_id,new.expires_at) on conflict do nothing;
          elsif tg_op = 'UPDATE' and old.status = 'ringing'
                and new.status = 'missed' then
            insert into public.bro_push_events(
              kind,source_id,conversation_id,sender_id,recipient_id,expires_at
            ) values ('missed_call',new.id,new.conversation_id,new.caller_id,
              new.callee_id,now() + interval '1 hour') on conflict do nothing;
          end if;
        end if;
        return new;
      end;
    $$;

    alter table public.conversation_participants enable row level security;
    alter table public.messages enable row level security;
    alter table public.conversations enable row level security;
    alter table public.call_sessions enable row level security;
    create policy "conversations for user with privacy" on public.conversation_participants
      for select using (true);
    create policy "Users can insert own conversation participants" on public.conversation_participants
      for insert with check (user_id=auth.uid());
    create policy "Users can delete own conversation participants" on public.conversation_participants
      for delete using (user_id=auth.uid());
    create policy "Users leave conversations" on public.conversation_participants
      for delete using (user_id=auth.uid());
    create policy "Members see co-participants" on public.conversation_participants
      for select using (user_id=auth.uid() or public.is_conversation_member(conversation_id));
    create policy "Users can view conversation participants" on public.conversation_participants
      for select using (user_id=auth.uid() or public.is_conversation_member(conversation_id));
    create policy "Users can view own conversation participants" on public.conversation_participants
      for select using (user_id=auth.uid());
    create policy "Participants update own last_read_at" on public.conversation_participants
      for update using (user_id=auth.uid()) with check (user_id=auth.uid());
    create policy "Participants update conversation settings" on public.conversations
      for update using (true) with check (true);
    create policy "Users can view own messages" on public.messages
      for select using (sender_id=auth.uid());
    create policy "Participants read messages" on public.messages
      for select using (true);
    create policy "Users can insert own messages" on public.messages
      for insert with check (sender_id=auth.uid());
    create policy "Users can update own messages" on public.messages
      for update using (sender_id=auth.uid()) with check (sender_id=auth.uid());
    create policy "Users can delete own messages" on public.messages
      for delete using (sender_id=auth.uid());
    create policy "Recipients mark messages read" on public.messages
      for update using (sender_id<>auth.uid())
      with check (sender_id<>auth.uid() and read_at is not null);
    create trigger bro_queue_message_push after insert on public.messages
      for each row execute function public.bro_queue_push();
    create trigger bro_queue_call_push after insert or update of status
      on public.call_sessions for each row execute function public.bro_queue_push();

    -- Model the live conversation RPC/view dependency chain before applying
    -- the draft. This verifies that replacement does not depend on a blank
    -- schema or leave the missed-call view behind.
    create view public.converse_rows
      with (security_barrier=true, security_invoker=false) as
    select c.id as conversation_id,c.created_at,c.updated_at,
      (select p.id from public.profiles p join public.conversation_participants cp
        on cp.user_id=p.id where cp.conversation_id=c.id and cp.user_id<>auth.uid() limit 1) as peer_id,
      (select p.username from public.profiles p join public.conversation_participants cp
        on cp.user_id=p.id where cp.conversation_id=c.id and cp.user_id<>auth.uid() limit 1) as peer_username,
      (select p.display_name from public.profiles p join public.conversation_participants cp
        on cp.user_id=p.id where cp.conversation_id=c.id and cp.user_id<>auth.uid() limit 1) as peer_display_name,
      (select p.avatar_url from public.profiles p join public.conversation_participants cp
        on cp.user_id=p.id where cp.conversation_id=c.id and cp.user_id<>auth.uid() limit 1) as peer_avatar_url,
      (select m.content from public.messages m where m.conversation_id=c.id
        order by m.created_at desc limit 1) as last_message,
      (select m.created_at from public.messages m where m.conversation_id=c.id
        order by m.created_at desc limit 1) as last_message_at,
      (select count(*) from public.messages m where m.conversation_id=c.id
        and m.sender_id<>auth.uid() and m.read_at is null) as unread_count,
      exists(select 1 from public.conversation_locks cl
        where cl.conversation_id=c.id and cl.user_id=auth.uid()) as is_locked,
      (select m.content_format from public.messages m where m.conversation_id=c.id
        order by m.created_at desc limit 1) as last_message_format,
      (select cp.is_archived from public.conversation_participants cp
        where cp.conversation_id=c.id and cp.user_id=auth.uid() limit 1) as is_archived
    from public.conversations c;
    create function public.get_conversations_for_user()
      returns table(conversation_id uuid,created_at timestamptz,updated_at timestamptz,
        peer_id uuid,peer_username text,peer_display_name text,peer_avatar_url text,
        last_message text,last_message_at timestamptz,unread_count int,is_locked boolean,
        is_circle boolean,circle_id uuid,circle_name text,circle_avatar_path text,
        last_message_format text,is_group boolean,group_id uuid,group_name text,
        group_avatar_path text,is_archived boolean)
      language sql stable security definer set search_path='' as $$
      select c.conversation_id,c.created_at,c.updated_at,c.peer_id,c.peer_username,
        c.peer_display_name,c.peer_avatar_url,c.last_message,c.last_message_at,
        c.unread_count::int,c.is_locked,false,null::uuid,null::text,null::text,
        c.last_message_format,gc.group_id is not null,g.id,g.name,g.avatar_path,c.is_archived
      from public.converse_rows c
      left join public.group_conversations gc on gc.conversation_id=c.conversation_id
      left join public.groups g on g.id=gc.group_id;
    $$;
    create function public.get_all_conversations_for_user()
      returns table(conversation_id uuid,created_at timestamptz,updated_at timestamptz,
        peer_id uuid,peer_username text,peer_display_name text,peer_avatar_url text,
        last_message text,last_message_at timestamptz,unread_count int,is_locked boolean,
        is_circle boolean,circle_id uuid,circle_name text,circle_avatar_path text,
        last_message_format text,is_group boolean,group_id uuid,group_name text,
        group_avatar_path text,is_archived boolean)
      language sql stable security definer set search_path='' as $$
      select * from public.get_conversations_for_user();
    $$;
    create view public.conversations_with_missed_calls as
      select c.*,0::bigint as missed_call_count
      from public.get_conversations_for_user() c;

    grant usage on schema public to authenticated, service_role;
    grant all on all tables in schema public to postgres;
    grant select, insert, update, delete on public.conversations,
      public.conversation_participants, public.messages, public.call_sessions
      to authenticated;
    grant select on public.profiles, public.groups, public.group_conversations to authenticated;
    grant select, insert, update, delete on public.scheduled_messages to authenticated, service_role;
    grant all on public.rate_limit_config, public.scheduled_message_rate_track to postgres, service_role;

    insert into auth.users values ('${a}'),('${b}'),('${c}'),('${d}'),('${e}');
    insert into public.profiles(id,username,display_name) values
      ('${a}','alice','Alice'),('${b}','bob','Bob'),
      ('${c}','carol','Carol'),('${d}','dave','Dave'),('${e}','erin','Erin');
    insert into public.conversations(id) values ('${legacy}'),('${group}'),('${other}');
    insert into public.conversation_participants(conversation_id,user_id) values
      ('${legacy}','${a}'),('${legacy}','${b}'),
      ('${group}','${a}'),('${group}','${b}'),('${group}','${c}'),
      ('${other}','${b}'),('${other}','${c}');
    insert into public.groups values ('${id(20)}','Group',null);
    insert into public.group_conversations values ('${id(20)}','${group}');
  `);
  await as('postgres');
  await run(read('../migrations/20270128000000_message_requests_and_rls.sql'));
  await run(`grant select, insert, update, delete on all tables in schema public to postgres;
    grant select on dm_message_requests to service_role;
    revoke all on public.bro_push_events from authenticated;
    grant select, insert on public.bro_push_events to service_role;
    grant usage,select on all sequences in schema public to postgres;`);

  // Client relationship probes are bound to the signed-in account, while a
  // service-role backend can still perform an explicit pair lookup.
  await as('authenticated', a);
  assert.equal(await rows(`select public.shares_conversation('${a}','${b}') as value`).then(r => r[0].value), true);
  await as('authenticated', c);
  assert.equal(await rows(`select public.shares_conversation('${a}','${b}') as value`).then(r => r[0].value), false);
  await as('service_role');
  assert.equal(await rows(`select public.shares_conversation('${a}','${b}') as value`).then(r => r[0].value), true);

  // A new DM is persistent pending state, visible to both directions, and not
  // yet a contact for privacy purposes.
  await as('authenticated', a);
  const pending = (await rows(`select public.get_or_create_dm('${a}','${d}') as id`))[0].id;
  assert.ok(pending);
  assert.equal((await serviceRows(`select status,sender_id,recipient_id from public.dm_message_requests where conversation_id='${pending}'`))[0].status, 'pending');
  assert.equal((await rows(`select request_status,request_direction from public.get_conversation_request_state('${pending}')`))[0].request_direction, 'outgoing');
  assert.equal(await rows(`select public.shares_conversation('${a}','${d}') as value`).then(r => r[0].value), false);
  await assert.rejects(rows(`select * from public.start_bro_call('${id(30)}','${pending}','${d}',false)`), /Call unavailable/);

  // The requester can send the first message; the recipient cannot reply yet.
  await run(`insert into public.messages(conversation_id,sender_id,content) values ('${pending}','${a}','hello');`);
  await as('authenticated', d);
  assert.equal((await rows(`select request_status,request_direction from public.get_conversation_request_state('${pending}')`))[0].request_direction, 'incoming');
  await assert.rejects(run(`insert into public.messages(conversation_id,sender_id,content) values ('${pending}','${d}','reply too early');`), /message request is not accepted|row-level security/);
  const incomingList = await rows(`select request_status,request_direction from public.get_all_conversations_for_user() where conversation_id='${pending}'`);
  assert.equal(incomingList[0].request_status, 'pending');
  assert.equal(incomingList[0].request_direction, 'incoming');
  const incomingView = await rows(`select request_status,request_direction,missed_call_count
    from public.conversations_with_missed_calls where conversation_id='${pending}'`);
  assert.equal(incomingView.length, 1);
  assert.equal(incomingView[0].request_status, 'pending');
  assert.equal(incomingView[0].request_direction, 'incoming');
  assert.equal(incomingView[0].missed_call_count, 0);

  // Membership is mandatory even if a client has table-level INSERT grants.
  await as('authenticated', a);
  await assert.rejects(run(`insert into public.messages(conversation_id,sender_id,content) values ('${other}','${a}','not a member');`), /not a conversation participant|row-level security/);
  await assert.rejects(run(`insert into public.conversation_participants(conversation_id,user_id) values ('${other}','${a}');`), /row-level security|permission denied/);
  // RLS filters a disallowed DELETE to zero rows rather than raising an error.
  await run(`delete from public.conversation_participants where conversation_id='${legacy}' and user_id='${a}';`);
  assert.equal((await serviceRows(`select count(*)::int n from public.conversation_participants where conversation_id='${legacy}' and user_id='${a}'`))[0].n, 1);

  // Accept unlocks replies, contact privacy, and direct calls.
  await as('authenticated', d);
  await run(`select public.accept_message_request('${pending}');`);
  assert.equal((await serviceRows(`select status from public.dm_message_requests where conversation_id='${pending}'`))[0].status, 'accepted');
  await run(`insert into public.messages(conversation_id,sender_id,content) values ('${pending}','${d}','accepted reply');`);
  await as('authenticated', a);
  assert.equal(await rows(`select public.shares_conversation('${a}','${d}') as value`).then(r => r[0].value), true);
  assert.equal((await rows(`select * from public.start_bro_call('${id(30)}','${pending}','${d}',false)`))[0].status, 'ringing');

  // Declining preserves rows/messages and hides only the recipient's list view.
  await as('authenticated', c);
  const declined = (await rows(`select public.get_or_create_dm('${c}','${d}') as id`))[0].id;
  await run(`insert into public.messages(conversation_id,sender_id,content) values ('${declined}','${c}','keep me');`);
  await as('authenticated', d);
  await run(`select public.decline_message_request('${declined}');`);
  assert.equal((await serviceRows(`select status,recipient_hidden from public.dm_message_requests where conversation_id='${declined}'`))[0].status, 'declined');
  assert.equal((await rows(`select count(*)::int n from public.conversation_participants where conversation_id='${declined}'`))[0].n, 2);
  assert.equal((await rows(`select count(*)::int n from public.messages where conversation_id='${declined}'`))[0].n, 1);
  assert.equal((await rows(`select count(*)::int n from public.converse_rows where conversation_id='${declined}'`))[0].n, 0);
  await assert.rejects(run(`insert into public.messages(conversation_id,sender_id,content) values ('${declined}','${d}','blocked');`), /message request is not accepted|row-level security/);
  await as('authenticated', c);
  assert.equal((await rows(`select count(*)::int n from public.converse_rows where conversation_id='${declined}'`))[0].n, 1);
  await assert.rejects(run(`insert into public.messages(conversation_id,sender_id,content) values ('${declined}','${c}','still blocked');`), /message request is not accepted/);
  // The original sender can explicitly retry, and the recipient can accept.
  await run(`select public.get_or_create_dm('${c}','${d}');`);
  assert.equal((await serviceRows(`select status,recipient_hidden from public.dm_message_requests where conversation_id='${declined}'`))[0].status, 'pending');
  await as('authenticated', d);
  await run(`select public.accept_message_request('${declined}');`);

  // Blocks apply to direct DMs, not to unrelated group members.
  await as('postgres');
  await run(`insert into public.blocked_users values ('${b}','${a}');`);
  await as('authenticated', a);
  await run(`insert into public.messages(conversation_id,sender_id,content) values ('${group}','${a}','group message');`);
  await assert.rejects(run(`insert into public.messages(conversation_id,sender_id,content) values ('${legacy}','${a}','direct blocked');`), /cannot message this user/);
  await as('postgres');
  await run(`delete from public.blocked_users;`);

  // Every message SELECT path enforces expiry; unsafe policies are gone.
  await as('authenticated', a);
  await run(`insert into public.messages(id,conversation_id,sender_id,content,expires_at) values ('${id(40)}','${legacy}','${a}','expired',now()-interval '1 minute'),('${id(41)}','${legacy}','${a}','visible',now()+interval '1 hour');`);
  assert.deepEqual((await rows(`select id from public.messages where conversation_id='${legacy}' and id in ('${id(40)}','${id(41)}') order by id`)).map(r => r.id), [id(41)]);
  const policies = await rows(`select tablename,policyname from pg_policies where schemaname='public' and tablename in ('messages','conversation_participants','conversations')`);
  assert.ok(!policies.some(p => p.policyname === 'conversations for user with privacy'));
  assert.ok(!policies.some(p => p.policyname === 'Users can view own messages'));
  assert.ok(!policies.some(p => p.policyname === 'Users can insert own messages'));
  assert.ok(!policies.some(p => p.policyname === 'Users can update own messages'));
  assert.ok(!policies.some(p => p.policyname === 'Participants update own last_read_at'));
  assert.ok(!policies.some(p => p.policyname === 'Participants update conversation settings'));
  assert.ok(policies.some(p => p.policyname === 'Recipients mark messages read'));
  assert.ok(!policies.some(p => p.policyname === 'Members see co-participants'));
  const missedCallColumns = await rows(`select column_name from information_schema.columns where table_schema='public' and table_name='conversations_with_missed_calls' order by ordinal_position`);
  assert.equal(missedCallColumns.length, 24);
  assert.deepEqual(missedCallColumns.map(r => r.column_name).slice(21), [
    'missed_call_count', 'request_status', 'request_direction',
  ]);

  // The existing message and call queue triggers remain installed. The
  // legacy dispatch fallback must not be replaced as part of request state.
  const queueTriggers = await rows(`select distinct event_object_table,trigger_name from information_schema.triggers where trigger_schema='public' and trigger_name in ('bro_queue_message_push','bro_queue_call_push') order by 1,2`);
  assert.deepEqual(queueTriggers, [
    { event_object_table: 'call_sessions', trigger_name: 'bro_queue_call_push' },
    { event_object_table: 'messages', trigger_name: 'bro_queue_message_push' },
  ]);
  assert.equal((await serviceRows(`select count(*)::int n from public.bro_push_events where source_id in (select id from public.messages where content='group message')`))[0].n, 1);

  // Settings and drafts use membership-checked RPCs, not broad table writes.
  await as('authenticated', a);
  await run(`insert into public.messages(id,conversation_id,sender_id,content)
    values ('${id(42)}','${legacy}','${a}','expiry propagation');`);
  await run(`select public.set_conversation_message_expiry('${legacy}', interval '60 seconds');`);
  assert.equal((await serviceRows(`select extract(epoch from message_expiry)::int as seconds from public.conversations where id='${legacy}'`))[0].seconds, 60);
  assert.ok((await serviceRows(`select expires_at from public.messages where id='${id(42)}'`))[0].expires_at);
  await run(`update public.conversations set message_expiry=interval '0' where id='${legacy}';`);
  assert.equal((await serviceRows(`select extract(epoch from message_expiry)::int as seconds from public.conversations where id='${legacy}'`))[0].seconds, 60);
  await run(`select public.set_conversation_draft('${legacy}','saved draft');`);
  assert.equal((await serviceRows(`select draft from public.conversation_participants where conversation_id='${legacy}' and user_id='${a}'`))[0].draft, 'saved draft');
  await run(`update public.conversation_participants set draft='forged' where conversation_id='${legacy}' and user_id='${a}';`);
  assert.equal((await serviceRows(`select draft from public.conversation_participants where conversation_id='${legacy}' and user_id='${a}'`))[0].draft, 'saved draft');

  // Forwarding checks both source and target request state. The requester can
  // forward the first message; the pending recipient cannot.
  await as('authenticated', b);
  const forwardingDm = (await rows(`select public.get_or_create_dm('${b}','${d}') as id`))[0].id;
  await run(`insert into public.messages(id,conversation_id,sender_id,content) values ('${id(50)}','${forwardingDm}','${b}','forward source');`);
  await run(`select public.forward_message('${id(50)}','${legacy}');`);
  await as('authenticated', e);
  const targetPending = (await rows(`select public.get_or_create_dm('${e}','${b}') as id`))[0].id;
  await as('authenticated', a);
  await run(`insert into public.messages(id,conversation_id,sender_id,content) values ('${id(51)}','${legacy}','${a}','target source');`);
  await as('authenticated', b);
  await assert.rejects(rows(`select public.forward_message('${id(51)}','${targetPending}')`), /message request is not accepted/);
  await as('authenticated', d);
  await assert.rejects(rows(`select public.forward_message('${id(50)}','${pending}')`), /message request is not accepted/);
  await assert.rejects(rows(`select public.set_conversation_message_expiry('${forwardingDm}',interval '60 seconds')`), /Message request is not accepted/);
  await assert.rejects(run(`insert into public.scheduled_messages(id,sender_id,conversation_id,content,scheduled_at) values ('${id(60)}','${d}','${forwardingDm}','too early',now()+interval '1 hour')`), /message request is not accepted/);

  // A pre-existing ringing row can be cleaned up, but cannot be accepted while
  // the request is pending.
  await as('postgres');
  await run(`alter table public.call_sessions disable trigger guard_call_session_request;
    insert into public.call_sessions(id,conversation_id,caller_id,callee_id,video,status)
    values ('${id(31)}','${forwardingDm}','${b}','${d}',false,'ringing');
    alter table public.call_sessions enable trigger guard_call_session_request;`);
  await as('authenticated', d);
  await assert.rejects(rows(`select * from public.advance_bro_call('${id(31)}','accept')`), /Call unavailable/);
  await as('authenticated', b);
  assert.equal((await rows(`select * from public.advance_bro_call('${id(31)}','end')`))[0].status, 'cancelled');

  // Request gating must not disable legacy calls in non-DM conversations.
  await as('authenticated', a);
  assert.equal((await rows(`select public.can_use_call_conversation('${group}') as value`))[0].value, true);
  await as('postgres');
  await run(`insert into public.call_sessions(id,conversation_id,caller_id,callee_id,video,status)
    values ('${id(32)}','${group}','${a}','${b}',false,'ringing');`);
  await as('authenticated', b);
  assert.equal((await rows(`select * from public.advance_bro_call('${id(32)}','accept')`))[0].status, 'accepted');
  await as('authenticated', a);
  assert.equal((await rows(`select * from public.advance_bro_call('${id(32)}','connected')`))[0].status, 'connected');
  assert.equal((await rows(`select * from public.advance_bro_call('${id(32)}','end')`))[0].status, 'completed');

  // Scheduled enqueue and dispatch use the same request and direct-block rules.
  await as('authenticated', b);
  await run(`insert into public.scheduled_messages(id,sender_id,conversation_id,content,scheduled_at) values ('${id(61)}','${b}','${forwardingDm}','scheduled hello',now()+interval '1 hour');`);
  await as('postgres');
  await run(`update public.scheduled_messages set scheduled_at=now()-interval '1 minute',next_attempt_at=now()-interval '1 minute' where id='${id(61)}';`);
  assert.equal((await rows(`select public.dispatch_scheduled_messages()`))[0].dispatch_scheduled_messages, 1);
  assert.equal((await serviceRows(`select count(*)::int n from public.messages where content='scheduled hello'`))[0].n, 1);
  await run(`insert into public.blocked_users values ('${b}','${a}');`);
  await as('authenticated', a);
  await run(`insert into public.scheduled_messages(id,sender_id,conversation_id,content,scheduled_at) values ('${id(62)}','${a}','${group}','scheduled group',now()+interval '1 hour');`);
  await as('postgres');
  await run(`update public.scheduled_messages set scheduled_at=now()-interval '1 minute',next_attempt_at=now()-interval '1 minute' where id='${id(62)}';`);
  assert.equal((await rows(`select public.dispatch_scheduled_messages()`))[0].dispatch_scheduled_messages, 1);
  assert.equal((await serviceRows(`select count(*)::int n from public.messages where content='scheduled group'`))[0].n, 1);
  await as('authenticated', a);
  await assert.rejects(run(`insert into public.scheduled_messages(id,sender_id,conversation_id,content,scheduled_at) values ('${id(63)}','${a}','${group}',repeat('x',4001),now()+interval '1 hour')`), /message too long/);
  await as('postgres');
  await run(`delete from public.blocked_users;`);

  // Direct sender updates cannot forge pin/expiry/read state; legitimate edits
  // still work. Recipient read updates use the real policy, while definer
  // maintenance functions retain their narrowly scoped internal write path.
  const groupMessageId = (await serviceRows(`select id from public.messages where content='group message'`))[0].id;
  await as('authenticated', a);
  await assert.rejects(run(`update public.messages set pinned_at=now() where id='${groupMessageId}'`), /senders may only edit message content/);
  await run(`select public.pin_message('${groupMessageId}',true);`);
  assert.ok((await serviceRows(`select pinned_at from public.messages where id='${groupMessageId}'`))[0].pinned_at);
  await run(`update public.messages set content='group edited',content_format='legacy_plaintext' where id='${groupMessageId}';`);
  assert.equal((await serviceRows(`select content from public.messages where id='${groupMessageId}'`))[0].content, 'group edited');
  await assert.rejects(run(`update public.messages set read_at=now() where id='${groupMessageId}'`), /senders may only edit message content/);
  await assert.rejects(run(`update public.messages set original_content='forged' where id='${groupMessageId}'`), /senders may only edit message content/);
  await as('authenticated', b);
  await assert.rejects(run(`update public.messages set content='forged',read_at=now() where id='${groupMessageId}'`), /recipients may only set read_at/);
  await run(`update public.messages set read_at=now() where id='${groupMessageId}';`);
  assert.ok((await serviceRows(`select read_at from public.messages where id='${groupMessageId}'`))[0].read_at);
  await as('postgres');
  await run(`update public.messages set read_at=null where id='${groupMessageId}';`);
  await as('authenticated', b);
  await run(`select public.mark_messages_read('${group}');`);
  assert.ok((await serviceRows(`select read_at from public.messages where id='${groupMessageId}'`))[0].read_at);

  // A definer wrapper must not turn into a blanket content-write capability.
  await as('postgres');
  await run(`create function public.unsafe_message_maintenance() returns void
    language plpgsql security definer set search_path='' as $$
    begin
      update public.messages set content='forged by definer'
      where id='${groupMessageId}';
    end;
    $$;`);
  await as('authenticated', a);
  await assert.rejects(rows(`select public.unsafe_message_maintenance()`),
    /unauthorized message maintenance update/);
  await as('postgres');
  await run(`drop function public.unsafe_message_maintenance()`);

  console.log('Message request lifecycle, RLS, RPC settings, forwarding, calls, scheduled dispatch, update guards and push queue passed.');
} catch (error) {
  console.error(error.stack ?? error, error.code ?? '', error.detail ?? '', error.where ?? '');
  process.exitCode = 1;
} finally {
  await db.close();
}
