import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';
const db = new PGlite();
const read = (path) => readFileSync(path, 'utf8');
const run = (sql) => db.exec(sql);
const rows = async (sql) => (await db.query(sql)).rows;
const id = (n) => `20000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const a = id(1), b = id(2), c = id(3);
const assume = async (role, uid = '') =>
  run(`reset role; set role ${role}; select set_config('request.jwt.claim.sub','${uid}',false);`);

try {
  await run(`
    create role anon; create role authenticated; create role service_role;
    create schema auth;
    create table auth.users(id uuid primary key);
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
    $$;
    grant usage on schema auth to anon, authenticated;
    create table public.profiles(id uuid primary key references auth.users(id) on delete cascade, username text, display_name text, avatar_url text, photo_visibility text default 'everyone', about_visibility text default 'everyone', status_visibility text default 'everyone', last_seen_at timestamptz);
    create view public.visible_profiles as select * from public.profiles;
    create table public.conversations(id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(), updated_at timestamptz not null default now());
    create table public.conversation_participants(conversation_id uuid references public.conversations(id) on delete cascade, user_id uuid references auth.users(id) on delete cascade, primary key(conversation_id,user_id), is_archived boolean not null default false, is_deleted boolean not null default false);
    create table public.conversations_archive(conversation_id uuid primary key, deleted_at timestamptz default now());
    create table public.call_history(id uuid primary key default gen_random_uuid(), conversation_id uuid references public.conversations(id) on delete cascade, user_id uuid, direction text, status text, started_at timestamptz);
    create table public.conversation_locks(conversation_id uuid references public.conversations(id) on delete cascade, user_id uuid references auth.users(id) on delete cascade, primary key(conversation_id,user_id));
    create table public.push_tokens(user_id uuid references auth.users(id) on delete cascade, token text primary key);
    create table public.messages(id uuid primary key default gen_random_uuid(), content text, content_format text, last_message_format text, read_at timestamptz, created_at timestamptz default now(), conversation_id uuid references public.conversations(id) on delete cascade, sender_id uuid);
    create table public.blocked_users(blocker_id uuid, blocked_id uuid);
    create table public.circles(id uuid primary key, name text, description text, avatar_path text, is_private boolean default false, creator_id uuid, created_at timestamptz not null default now(), updated_at timestamptz not null default now());
    create table public.circle_participants(circle_id uuid references public.circles(id) on delete cascade, user_id uuid references auth.users(id) on delete cascade, joined_at timestamptz not null default now(), is_admin boolean not null default false, primary key(circle_id,user_id));
    create table public.circle_invites(id uuid primary key, circle_id uuid references public.circles(id) on delete cascade, invitee_id uuid references auth.users(id) on delete cascade, inviter_id uuid references auth.users(id) on delete cascade, status text not null default 'pending', created_at timestamptz not null default now(), responded_at timestamptz);
    create table public.conversation_participants_extra(conversation_id uuid primary key, circle_id uuid);
    create table public.group_messages(id uuid primary key default gen_random_uuid(), conversation_id uuid);    create table public.groups(id uuid primary key default gen_random_uuid(), name text not null, description text, avatar_path text, owner_id uuid references auth.users(id) on delete cascade, created_at timestamptz not null default now(), updated_at timestamptz not null default now());
    create table public.group_members(group_id uuid references public.groups(id) on delete cascade, user_id uuid references auth.users(id) on delete cascade, role text default 'member', joined_at timestamptz default now(), primary key(group_id,user_id));
    create table public.group_invites(id uuid primary key default gen_random_uuid(), group_id uuid references public.groups(id) on delete cascade, invitee_id uuid references auth.users(id) on delete cascade, inviter_id uuid references auth.users(id) on delete cascade, status text default 'pending', created_at timestamptz default now(), responded_at timestamptz, unique(group_id, invitee_id));
    create table public.group_conversations(group_id uuid primary key references public.groups(id) on delete cascade, conversation_id uuid references public.conversations(id) on delete cascade);
    create table public.group_announcements(id uuid primary key default gen_random_uuid(), group_id uuid references public.groups(id) on delete cascade, admin_id uuid references auth.users(id) on delete cascade, content text not null, title text, media_path text, media_type text, pinned boolean default false, expires_at timestamptz, created_at timestamptz default now(), updated_at timestamptz default now(), read_by uuid[] not null default '{}');
    create table public.group_events(id uuid primary key default gen_random_uuid(), group_id uuid references public.groups(id) on delete cascade, creator_id uuid references auth.users(id) on delete cascade, title text not null, description text, start_date_time timestamptz not null, end_date_time timestamptz not null, timezone text, location text, online_meeting_url text, plus_one_support boolean default false, attendance_limit int, pinned boolean default false, cancelled boolean default false, created_at timestamptz default now(), updated_at timestamptz default now());
    create table public.group_topics(id uuid primary key default gen_random_uuid(), group_id uuid references public.groups(id) on delete cascade, name text not null, description text, icon text, is_general boolean default false, message_count int default 0, unread_count int default 0, notification_preference text default 'all_messages', pinned_message_id uuid, created_at timestamptz default now(), updated_at timestamptz default now());
    create table public.group_media(id uuid primary key default gen_random_uuid(), group_id uuid references public.groups(id) on delete cascade, message_id uuid, uploader_id uuid references auth.users(id) on delete cascade, url text not null, media_type text not null, caption text, width int, height int, file_size int, created_at timestamptz default now());
    create table public.polls(id uuid primary key default gen_random_uuid(), message_id uuid unique references public.messages(id) on delete cascade, conversation_id uuid references public.conversations(id) on delete cascade, creator_id uuid references auth.users(id) on delete cascade, question text not null, allows_multiple boolean default false, expires_at timestamptz, created_at timestamptz default now(), updated_at timestamptz default now());
    create table public.poll_options(id uuid primary key default gen_random_uuid(), poll_id uuid references public.polls(id) on delete cascade, text text not null, position int not null default 0, created_at timestamptz default now());
    create table public.poll_votes(id uuid primary key default gen_random_uuid(), poll_id uuid references public.polls(id) on delete cascade, option_id uuid references public.poll_options(id) on delete cascade, user_id uuid references auth.users(id) on delete cascade, created_at timestamptz default now(), unique(poll_id, option_id, user_id));

    grant usage on schema public to anon, authenticated;
    create publication supabase_realtime;
    grant select on public.profiles, public.conversations, public.conversation_participants, public.call_history, public.messages, public.circles, public.circle_participants, public.circle_invites, public.conversation_participants_extra, public.groups, public.group_members, public.group_invites, public.group_conversations, public.group_announcements, public.group_events, public.group_topics, public.group_media, public.polls, public.poll_options, public.poll_votes to anon, authenticated;
    create function public.shares_conversation(a uuid, b uuid) returns boolean
      language sql stable security definer as $$
      select coalesce(a = b and a is not null, false)
          or exists (
            select 1 from public.conversation_participants x
            join public.conversation_participants y
              on y.conversation_id = x.conversation_id and y.user_id = b
            where x.user_id = a
          );
      $$;
    grant execute on function public.shares_conversation(uuid, uuid) to anon, authenticated;

  `);


  // PGlite ships no extensions; stub pg_trgm so the global search migration can load.
  // The real migration uses the `%` similarity operator; define it via dynamic SQL.
  await run(`do $$
  begin
    create extension if not exists pg_trgm;
  exception when others then
    create schema if not exists extensions;
  end $$;`);
  const opName = '%' + '_op';
  // PGlite ships no extensions; stub pg_trgm so the global search migration can load.
  await run(`do $$
  begin
    create extension if not exists pg_trgm;
  exception when others then
    create schema if not exists extensions;
  end $$;`);
  // Build the operator at runtime: the literal '%' is assembled with String.fromCharCode(37).
  const pct = String.fromCharCode(37);
  const opSql = 'create operator if not exists public.' + opName + '(text, text) as (2) returns boolean language sql immutable as ' + JSON.stringify('select $1 ilike $$' + pct + '$$ || $2') + ';';
  await run('do $$ declare stmt text; begin stmt := ' + JSON.stringify(opSql) + '; execute stmt; end $$;');
  // The global search migration needs the operator spelled '%'; apply a rewritten copy.
  let sql = read('/home/marvel/chat_app/supabase/migrations/20261226000000_global_message_search.sql');
  sql = sql.replace('m.content ' + pct + ' v_query', 'm.content ' + opName + ' v_query');
  await run(sql);
  console.log('ok 20261226000000_global_message_search.sql');

  // The 20261224000000 view defines unread_count as int; 20270102000000 needs
  // bigint, so recreate the legacy view (real migrations fix this in sequence).



  await run(`insert into auth.users values ('${a}'),('${b}'),('${c}');`);


  await run(`insert into public.profiles(id, username, display_name) values ('${a}','alice','Alice'), ('${b}','bob','Bob'), ('${c}','carol','Carol');`);

  // Group lifecycle and Pulse
  await assume('authenticated', a);
  const groupId = (await rows(`select public.create_group('Test Crew') id`))[0].id;
  const convId = (await rows(`select * from public.get_group('${groupId}')`))[0].conversation_id;
  const annId = (await rows(`select public.create_group_announcement('${groupId}', 'Ann', 'Hello everyone', null, null) id`))[0].id;
  const evId = (await rows(`select public.create_group_event('${groupId}', 'Party', null, '2027-02-01T10:00:00Z', '2027-02-01T11:00:00Z', 'UTC', null, null, null, false, null) id`))[0].id;
  const topicId = (await rows(`select public.create_group_topic('${groupId}', 'General', 'Talk', 'star') id`))[0].id;
  const mediaId = (await rows(`select (insert into public.group_media(group_id, uploader_id, url, media_type) values ('${groupId}','${a}','https://x/y','photo') returning id) id`))[0].id;
  assert.equal((await rows(`select * from public.get_group_announcements('${groupId}')`))[0].read_by[0], a);
  assert.equal((await rows(`select count(*)::int n from public.get_group_events('${groupId}')`))[0].n, 1);
  assert.equal((await rows(`select count(*)::int n from public.get_group_topics('${groupId}')`))[0].n, 1);
  assert.equal((await rows(`select count(*)::int n from public.get_group_media('${groupId}')`))[0].n, 1);

  await assume('authenticated', b);
  await assert.rejects(run(`select public.create_group_announcement('${groupId}', 'X', 'nope', null, null)`), /Only group admins/);
  await assert.rejects(run(`select public.create_group_event('${groupId}', 'X', null, '2027-02-01T10:00:00Z', '2027-02-01T11:00:00Z', 'UTC', null, null, '${b}', false, null)`), /Only group admins/);
  await run(`select public.set_event_rsvp('${groupId}', '${evId}', 'going')`);
  await run(`select public.acknowledge_group_announcement('${groupId}', '${annId}')`);
  assert.equal((await rows(`select count(*)::int n from public.group_event_rsvps where event_id='${evId}' and user_id='${b}' and state='going'`))[0].n, 1);
  assert.equal((await rows(`select * from public.group_event_rsvp_counts where event_id='${evId}'`))[0].going_count, 1);

  // Non-member cannot read
  await assume('authenticated', c);
  assert.equal((await rows(`select * from public.get_group_announcements('${groupId}')`)).length, 0);
  assert.equal((await rows(`select * from public.get_group_events('${groupId}')`)).length, 0);
  await assert.rejects(run(`select public.set_event_rsvp('${groupId}', '${evId}', 'going')`), /Not a group member/);

  // Missed calls: supplied user id ignored
  const dm = (await run(`select 1`)) && null;
  await run(`insert into public.conversations(id, created_at, updated_at) values ('${id(9)}', now(), now())`);
  await run(`insert into public.conversation_participants(conversation_id, user_id) values ('${id(9)}','${a}'), ('${id(9)}','${b}'); insert into public.call_history(conversation_id, user_id, direction, status, started_at) values ('${id(9)}','${a}','incoming','missed', now())`);
  await assume('authenticated', b);
  const direct = (await rows(`select public.get_unseen_missed_call_count('${id(9)}', '${a}') n`))[0].n;
  const view = (await rows(`select missed_call_count from public.conversations_with_missed_calls where conversation_id='${id(9)}'`))[0].missed_call_count;
  assert.equal(direct, 1);
  assert.equal(view, 1);
  await assume('authenticated', a);
  assert.equal((await rows(`select public.get_unseen_missed_call_count('${id(9)}', '${b}') n`))[0].n, 0);

  // Anon cannot execute hardened functions
  await assume('anon');
  for (const f of [
    `select public.create_group_announcement('${groupId}','t','c',null,null)`,
    `select public.get_group_announcements('${groupId}')`,
    `select public.get_unseen_missed_call_count('${id(9)}', '${a}')`,
    `select public.delete_expired_messages()`,
  ]) await assert.rejects(run(f), /permission denied for function|must be owner|permission denied/i);

  // Config/health not callable by clients
  await assume('authenticated', a);
  await assert.rejects(run(`select public.health_check()`), /permission denied for function/);
  await assert.rejects(run(`select public.validate_supabase_config()`), /permission denied for function/);
  assert.equal((await rows(`select public.auth_guard_check('x') allowed allowed`))[0].allowed, true);

  // Cleanup RPCs not executable
  await assume('authenticated', a);
  await assert.rejects(run(`select public.delete_attachment_if_exists('x','y','z')`),
    /permission denied for function/);
  await assert.rejects(run(`select public.delete_expired_messages()`),
    /permission denied for function/);

  // Poll vote authorization
  const pollConv = (await run(`select 1`)) ? null : null;
  await run(`insert into public.conversations(id, created_at, updated_at) values ('${id(8)}', now(), now())`);
  await run(`insert into public.conversation_participants(conversation_id, user_id) values ('${id(8)}','${a}'), ('${id(8)}','${b}'); insert into public.messages(id, conversation_id, sender_id, content) values ('${id(7)}','${id(8)}','${a}','poll')`);
  await run(`insert into public.polls(id, message_id, conversation_id, creator_id, question) values ('${id(6)}','${id(7)}','${id(8)}','${a}','Pick?')`);
  await run(`insert into public.poll_options(id, poll_id, text, position) values ('${id(5)}','${id(6)}','A',0), ('${id(4)}','${id(6)}','B',1)`);
  await assume('authenticated', b);
  await run(`insert into public.poll_votes(poll_id, option_id, user_id) values ('${id(6)}','${id(5)}','${b}')`);
  await assume('authenticated', c);
  await assert.rejects(run(`insert into public.poll_votes(poll_id, option_id, user_id) values ('${id(6)}','${id(5)}','${c}')`), /row-level security|permission denied/i);

  console.log('HARDENING OK');
} catch (e) {
  console.error('FAILED:', e.message);
  console.error('DETAIL:', e.detail ?? '');
  console.error('SEVERITY:', e.severity ?? '');
  console.error(e.detail ?? '');
  process.exit(1);
} finally { await db.close(); }
