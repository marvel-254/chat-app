import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const run = (sql) => db.exec(sql);
const rows = async (sql) => (await db.query(sql)).rows;
const id = (n) => `24000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const a = id(1), b = id(2), c = id(3), d = id(4);
const legacyGroup = id(10), legacyGroupNoMembers = id(11), legacyGroupFallback = id(12);
const legacyConv = id(20), dmConv = id(21);
const as = (role, uid = '') => run(
  `reset role; set role ${role}; select set_config('request.jwt.claim.sub','${uid}',false);`
);

try {
  await run(`
    create role anon;
    create role authenticated;
    create schema auth;
    create table auth.users(id uuid primary key);
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
    $$;
    grant usage on schema auth to anon, authenticated;
    create publication supabase_realtime;
    create table public.conversations(
      id uuid primary key default gen_random_uuid(),
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    );
    create table public.conversation_participants(
      conversation_id uuid references public.conversations(id) on delete cascade,
      user_id uuid references auth.users(id) on delete cascade,
      primary key (conversation_id, user_id)
    );
    create table public.conversation_participants_extra(
      conversation_id uuid primary key,
      circle_id uuid
    );
    create table public.profiles(
      id uuid primary key references auth.users(id) on delete cascade,
      username text not null,
      display_name text,
      avatar_url text
    );
    create view public.visible_profiles as
      select id, username, display_name, avatar_url from public.profiles;
    create table public.blocked_users(blocker_id uuid, blocked_id uuid);
    create table public.call_history(
      id uuid primary key default gen_random_uuid(),
      conversation_id uuid references public.conversations(id) on delete cascade,
      user_id uuid,
      direction text,
      status text,
      started_at timestamptz
    );
    create table public.messages(
      id uuid primary key default gen_random_uuid(),
      conversation_id uuid references public.conversations(id) on delete cascade,
      sender_id uuid,
      content text,
      read_at timestamptz
    );
    create table public.circles(
      id uuid primary key,
      name text,
      description text,
      avatar_path text,
      is_private boolean default true,
      creator_id uuid,
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    );
    create table public.circle_participants(
      circle_id uuid references public.circles(id) on delete cascade,
      user_id uuid references auth.users(id) on delete cascade,
      joined_at timestamptz not null default now(),
      is_admin boolean not null default false,
      primary key (circle_id, user_id)
    );
    create table public.circle_invites(
      id uuid primary key,
      circle_id uuid references public.circles(id) on delete cascade,
      invitee_id uuid references auth.users(id) on delete cascade,
      inviter_id uuid references auth.users(id) on delete cascade,
      status text not null default 'pending',
      created_at timestamptz not null default now(),
      responded_at timestamptz
    );
    create view public.converse_rows as
      select c.id as conversation_id, c.created_at, c.updated_at,
             null::uuid as peer_id, null::text as peer_username,
             null::text as peer_display_name, null::text as peer_avatar_url,
             (select m.content from public.messages m where m.conversation_id = c.id
               order by m.id desc limit 1) as last_message,
             null::timestamptz as last_message_at,
             0::int as unread_count, false as is_locked,
             'plaintext'::text as last_message_format
      from public.conversations c;
  `);

  await run(`
    insert into auth.users values ('${a}'), ('${b}'), ('${c}'), ('${d}');
    insert into public.profiles values
      ('${a}','alice','Alice',null),
      ('${b}','bob','Bob',null),
      ('${c}','carol','Carol',null),
      ('${d}','dave','Dave',null);
    insert into public.circles (id, name, description, avatar_path, creator_id) values
      ('${legacyGroup}', 'Studio', 'Old circle', 'circles/old.png', '${a}'),
      ('${legacyGroupNoMembers}', 'No Members', null, null, '${b}'),
      ('${legacyGroupFallback}', 'Fallback', null, null, null);
    insert into public.circle_participants (circle_id, user_id, is_admin) values
      ('${legacyGroup}', '${a}', true),
      ('${legacyGroup}', '${b}', false),
      ('${legacyGroupFallback}', '${c}', true);
    insert into public.circle_invites (id, circle_id, invitee_id, inviter_id)
      values ('${id(30)}', '${legacyGroup}', '${c}', '${a}');
    insert into public.conversations (id) values ('${legacyConv}'), ('${dmConv}');
    insert into public.conversation_participants values
      ('${legacyConv}', '${a}'), ('${legacyConv}', '${b}'), ('${legacyConv}', '${d}'),
      ('${dmConv}', '${a}'), ('${dmConv}', '${b}');
    insert into public.conversation_participants_extra values
      ('${legacyConv}', '${legacyGroup}'),
      ('${id(22)}', '${legacyGroupNoMembers}');
    insert into public.messages (conversation_id, sender_id, content)
      values ('${legacyConv}', '${a}', 'legacy group message');
    grant select on public.conversations, public.conversation_participants,
      public.messages to authenticated;
  `);

  await run(read('../migrations/20261224000000_groups_replacement.sql'));

  // Legacy data is migrated, invalid links replaced, and stray participants removed.
  await as('postgres');
  assert.equal((await rows(`select count(*)::int n from public.groups`))[0].n, 3);
  assert.deepEqual(
    (await rows(`select name, owner_id from public.groups order by name`)).map(r => [r.name, r.owner_id]),
    [['Fallback', c], ['No Members', b], ['Studio', a]]
  );
  const migratedMembers = await rows(`
    select user_id, role from public.group_members
    where group_id = '${legacyGroup}' order by user_id
  `);
  assert.deepEqual(migratedMembers.map(r => r.role), ['owner', 'member']);
  assert.equal(migratedMembers[1].user_id, b);
  const legacyInvite = (await rows(`
    select status from public.group_invites where group_id='${legacyGroup}' and invitee_id='${c}'
  `))[0];
  assert.equal(legacyInvite.status, 'pending');
  assert.equal((await rows(`
    select conversation_id from public.group_conversations where group_id='${legacyGroup}'
  `))[0].conversation_id, legacyConv);
  const legacyParticipants = (await rows(`
    select user_id from public.conversation_participants
    where conversation_id='${legacyConv}' order by user_id
  `)).map(r => r.user_id);
  assert.deepEqual(legacyParticipants, [a, b]);
  const generatedForEmptyGroup = (await rows(`
    select gc.conversation_id from public.group_conversations gc
    where gc.group_id='${legacyGroupNoMembers}'
  `))[0].conversation_id;
  assert.ok(generatedForEmptyGroup);
  assert.notEqual(generatedForEmptyGroup, id(22));
  assert.equal((await rows(`
    select count(*)::int n from public.conversation_participants
    where conversation_id='${generatedForEmptyGroup}' and user_id='${b}'
  `))[0].n, 1);
  assert.deepEqual(
    (await rows(`select * from public.group_conversations where group_id='${legacyGroupFallback}'`)).length,
    1
  );

  const published = (await rows(`
    select tablename from pg_publication_tables
    where pubname='supabase_realtime' and schemaname='public'
  `)).map(r => r.tablename);
  for (const table of ['groups', 'group_members', 'group_invites', 'group_conversations']) {
    assert.ok(published.includes(table), `${table} missing from Realtime publication`);
  }

  // Private groups are invisible to non-members and direct writes are denied.
  await as('authenticated', d);
  assert.equal((await rows(`select * from public.groups where id='${legacyGroup}'`)).length, 0);
  assert.equal((await rows(`select * from public.get_my_groups()`)).length, 0);
  assert.equal((await rows(`select * from public.get_group('${legacyGroup}')`)).length, 0);
  await assert.rejects(
    run(`insert into public.groups(name, owner_id) values ('Direct','${d}')`),
    /permission denied/i
  );
  await assert.rejects(
    run(`insert into public.group_members(group_id, user_id, role)
         values ('${legacyGroup}','${d}','owner')`),
    /permission denied/i
  );

  // Full lifecycle: create, validate, edit, invite, accept, roles, transfer, remove, leave, delete.
  await as('authenticated', a);
  await assert.rejects(run(`select public.create_group('   ')`), /Invalid group name/);
  await assert.rejects(run(`select public.create_group('${'x'.repeat(101)}')`), /Invalid group name/);
  await assert.rejects(run(`select public.create_group('Test','${'x'.repeat(501)}')`), /Description is too long/);
  const groupId = (await rows(`select public.create_group(' Crew ', '  Close friends  ', 'groups/a.png') id`))[0].id;
  assert.ok(groupId);
  const created = (await rows(`select * from public.get_group('${groupId}')`))[0];
  assert.equal(created.name, 'Crew');
  assert.equal(created.description, 'Close friends');
  assert.equal(created.my_role, 'owner');
  assert.equal(created.member_count, 1);
  const crewConv = created.conversation_id;
  assert.ok(crewConv);
  assert.equal((await rows(`select count(*)::int n from public.conversation_participants
    where conversation_id='${crewConv}' and user_id='${a}'`))[0].n, 1);

  await as('authenticated', b);
  await assert.rejects(run(`select public.update_group('${groupId}','Hijacked')`), /Only group admins/);
  await assert.rejects(run(`select public.invite_to_group('${groupId}','${c}')`), /Only group admins/);
  await as('authenticated', a);
  await run(`select public.invite_to_group('${groupId}','${b}')`);
  await assert.rejects(run(`select public.invite_to_group('${groupId}','${a}')`), /Choose another user/);
  await as('authenticated', b);
  assert.equal((await rows(`select * from public.group_pending_invites()`))[0].group_name, 'Crew');
  const inviteB = (await rows(`select * from public.group_pending_invites()`))[0].invite_id;
  await run(`select public.accept_group_invite('${inviteB}')`);
  assert.equal((await rows(`select role from public.group_members
    where group_id='${groupId}' and user_id='${b}'`))[0].role, 'member');
  assert.equal((await rows(`select count(*)::int n from public.conversation_participants
    where conversation_id='${crewConv}' and user_id='${b}'`))[0].n, 1);
  await assert.rejects(run(`select public.accept_group_invite('${inviteB}')`), /Invite unavailable/);

  await as('authenticated', a);
  await run(`select public.set_group_member_role('${groupId}','${b}','admin')`);
  assert.equal((await rows(`select role from public.group_members
    where group_id='${groupId}' and user_id='${b}'`))[0].role, 'admin');
  await as('authenticated', b);
  await run(`select public.update_group('${groupId}', null, '', 'groups/b.png')`);
  const edited = (await rows(`select * from public.get_group('${groupId}')`))[0];
  assert.equal(edited.description, null);
  assert.equal(edited.avatar_path, 'groups/b.png');
  await run(`select public.invite_to_group('${groupId}','${c}')`);
  await run(`select public.invite_to_group('${groupId}','${d}')`);
  await as('authenticated', c);
  const inviteCForC = (await rows(`select * from public.group_pending_invites()`))[0].invite_id;
  await run(`select public.accept_group_invite('${inviteCForC}')`);
  await as('authenticated', d);
  const inviteD = (await rows(`select * from public.group_pending_invites()`))[0].invite_id;
  await run(`select public.decline_group_invite('${inviteD}')`);
  await assert.rejects(run(`select public.decline_group_invite('${inviteD}')`), /Invite unavailable/);
  await as('authenticated', b);
  await run(`select public.invite_to_group('${groupId}','${d}')`);
  const reinvited = (await rows(`select * from public.group_invites_for_group('${groupId}')`))[0];
  assert.equal(reinvited.invitee_id, d);
  await run(`select public.revoke_group_invite('${reinvited.invite_id}')`);
  assert.equal((await rows(`select count(*)::int n from public.group_invites_for_group('${groupId}')`))[0].n, 0);

  // Admin cannot remove an admin; owner can.
  await as('authenticated', a);
  await run(`select public.set_group_member_role('${groupId}','${c}','admin')`);
  await as('authenticated', b);
  await assert.rejects(
    run(`select public.remove_group_member('${groupId}','${c}')`),
    /Only the owner can remove admins/
  );
  await as('authenticated', c);
  await assert.rejects(run(`select public.remove_group_member('${groupId}','${b}')`), /Only the owner/);
  await as('authenticated', a);
  await run(`select public.remove_group_member('${groupId}','${b}')`);
  assert.equal((await rows(`select count(*)::int n from public.conversation_participants
    where conversation_id='${crewConv}' and user_id='${b}'`))[0].n, 0);

  // Owner cannot leave; only the owner deletes; transfer makes the old owner admin.
  await assert.rejects(run(`select public.leave_group('${groupId}')`), /Transfer ownership/);
  await as('authenticated', c);
  await assert.rejects(run(`select public.delete_group('${groupId}')`), /Only the owner/);
  await as('authenticated', a);
  await run(`select public.transfer_group_ownership('${groupId}','${c}')`);
  assert.equal((await rows(`select owner_id from public.groups where id='${groupId}'`))[0].owner_id, c);
  assert.equal((await rows(`select role from public.group_members
    where group_id='${groupId}' and user_id='${a}'`))[0].role, 'admin');
  await as('authenticated', a);
  await run(`select public.leave_group('${groupId}')`);
  assert.equal((await rows(`select count(*)::int n from public.conversation_participants
    where conversation_id='${crewConv}' and user_id='${a}'`))[0].n, 0);
  await as('authenticated', c);
  await run(`select public.delete_group('${groupId}')`);
  assert.equal((await rows(`select count(*)::int n from public.groups where id='${groupId}'`))[0].n, 0);
  assert.equal((await rows(`select count(*)::int n from public.conversations where id='${crewConv}'`))[0].n, 0);
  assert.equal((await rows(`select count(*)::int n from public.conversation_participants
    where conversation_id='${crewConv}'`))[0].n, 0);

  // Group-aware conversation list: one row per conversation, no fake peer for groups.
  await as('authenticated', a);
  const allRows = await rows(`select * from public.get_all_conversations_for_user()`);
  const legacyRow = allRows.find(r => r.conversation_id === legacyConv);
  assert.ok(legacyRow);
  assert.equal(legacyRow.is_group, true);
  assert.equal(legacyRow.group_id, legacyGroup);
  assert.equal(legacyRow.group_name, 'Studio');
  assert.equal(legacyRow.peer_id, null);
  assert.equal(legacyRow.peer_username, null);
  assert.equal(allRows.filter(r => r.conversation_id === legacyConv).length, 1);
  const dmRow = allRows.find(r => r.conversation_id === dmConv);
  assert.ok(dmRow);
  assert.equal(dmRow.is_group, false);
  assert.equal(dmRow.group_id, null);
  const directRows = await rows(`select * from public.get_conversations_for_user()`);
  assert.equal(directRows.length, allRows.length);
  assert.equal((await rows(`select * from public.get_group_for_conversation('${legacyConv}')`))[0].id, legacyGroup);

  // Friend suggestions use group membership, not legacy circles.
  await as('postgres');
  await run(`
    alter table public.profiles
      add column last_seen_at timestamptz,
      add column profile_status text,
      add column profile_color text;
    drop view public.visible_profiles;
    create view public.visible_profiles as
      select id, username, display_name, avatar_url, last_seen_at,
        profile_status, profile_color from public.profiles;
    create table public.user_follows(follower_id uuid, followed_id uuid);
    create table public.close_friend_members(owner_id uuid, friend_id uuid);
    create function public.get_mutual_connections_count(uuid, uuid) returns int
      language sql stable as 'select 0';
  `);
  await run(read('../migrations/20261118010000_fix_friend_suggestion_access_and_groups.sql'));
  await run(read('../migrations/20261224010000_group_friend_suggestions.sql'));
  await as('authenticated', a);
  const suggestGroup = (await rows(`select public.create_group('Suggestions') id`))[0].id;
  await run(`select public.invite_to_group('${suggestGroup}','${d}')`);
  await as('authenticated', d);
  const suggestInvite = (await rows(`select * from public.group_pending_invites()`))[0].invite_id;
  await run(`select public.accept_group_invite('${suggestInvite}')`);
  await as('authenticated', a);
  const shared = await rows(`select * from public.get_friend_suggestions_by_category('groups', 10)`);
  assert.ok(shared.some(r => r.user_id === d && r.suggestion_type === 'Shared groups' && r.mutual_count === 1));
  assert.ok(!shared.some(r => r.user_id === b), 'DM peers must not be suggested');
  const allSuggestions = await rows(`select * from public.get_friend_suggestions(20, 0)`);
  assert.ok(allSuggestions.some(r => r.user_id === d && r.suggestion_type === 'Shared groups'));
  assert.equal(allSuggestions.some(r => r.suggestion_type === 'From your circles'), false);

  // Anon cannot call group RPCs.
  await as('anon');
  await assert.rejects(run(`select public.get_my_groups()`), /permission denied/i);

  console.log('Groups migration, privacy, lifecycle, Realtime and conversation list passed.');
} catch (error) {
  console.error(error.stack ?? error, error.code ?? '', error.detail ?? '');
  process.exitCode = 1;
} finally {
  await db.close();
}
