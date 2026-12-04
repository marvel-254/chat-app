import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const run = (sql) => db.exec(sql);
const rows = async (sql) => (await db.query(sql)).rows;
const id = (n) => `40000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const viewer = id(1);      // The user calling the RPC
const peerEveryone = id(2); // Peer with photo_visibility = 'everyone'
const peerContacts = id(3); // Peer with photo_visibility = 'contacts'
const peerNobody = id(4);   // Peer with photo_visibility = 'nobody'
const conv1 = id(10);      // Conversation viewer + peerEveryone
const conv2 = id(11);      // Conversation viewer + peerContacts
const conv3 = id(12);      // Conversation viewer + peerNobody

const assume = (role, uid = '') => run(
  `reset role; set role ${role}; select set_config('request.jwt.claim.sub','${uid}',false);`
);

try {
  await run(read('./bro_fixture.sql'));
  
  // Add missing columns to conversations table and create profiles table
  await run(`
    alter table public.conversations 
      add column created_at timestamptz default now(),
      add column updated_at timestamptz default now();
    alter table public.messages 
      add column if not exists created_at timestamptz default now(),
      add column if not exists content_format text default 'plaintext',
      add column if not exists read_at timestamptz,
      add column if not exists sender_id uuid;
    create table if not exists public.circles (
      id uuid primary key,
      name text,
      avatar_path text
    );
    create table if not exists public.conversation_locks (
      conversation_id uuid references public.conversations(id) on delete cascade,
      user_id uuid references auth.users(id) on delete cascade,
      primary key (conversation_id, user_id)
    );
    create table public.profiles (
      id uuid primary key,
      username text,
      display_name text,
      avatar_url text,
      photo_visibility text not null default 'everyone'
        check (photo_visibility in ('everyone', 'contacts', 'nobody'))
    );
    create or replace function public.shares_conversation(a uuid, b uuid)
    returns boolean language sql stable security definer set search_path = '' as $$
      select exists (
        select 1 from public.conversation_participants p1
        join public.conversation_participants p2 on p2.conversation_id = p1.conversation_id
        where p1.user_id = a and p2.user_id = b
      );
    $$;
  `);
  
  // Create users
  await run(`reset role;`);
  await run(`
    insert into auth.users values ('${viewer}'),('${peerEveryone}'),('${peerContacts}'),('${peerNobody}');
    insert into public.profiles (id, username, display_name, avatar_url, photo_visibility) values
      ('${viewer}', 'viewer', 'Viewer', 'viewer.jpg', 'everyone'),
      ('${peerEveryone}', 'peerEveryone', 'Peer Everyone', 'everyone.jpg', 'everyone'),
      ('${peerContacts}', 'peerContacts', 'Peer Contacts', 'contacts.jpg', 'contacts'),
      ('${peerNobody}', 'peerNobody', 'Peer Nobody', 'nobody.jpg', 'nobody');
  `);
  
  // Create conversations
  await run(`
    insert into public.conversations (id) values ('${conv1}'),('${conv2}'),('${conv3}');
    insert into public.conversation_participants (conversation_id, user_id) values
      ('${conv1}', '${viewer}'), ('${conv1}', '${peerEveryone}'),
      ('${conv2}', '${viewer}'), ('${conv2}', '${peerContacts}'),
      ('${conv3}', '${viewer}'), ('${conv3}', '${peerNobody}');
  `);
  
  // Run the original migration that creates the view
  await run(read('../migrations/20261201100000_conversation_preview_content_format.sql'));
  
  // Run our fix migration
  await run(read('../migrations/20261215130000_fix_converse_rows_photo_visibility.sql'));
  
  // Grant select on the view to authenticated
  await run(`grant select on public.converse_rows to authenticated;`);
  
  // Test as the viewer
  await assume('authenticated', viewer);
  
  // Test 1: peer with photo_visibility = 'everyone' -> avatar_url should be visible
  const r1 = await rows(`select peer_avatar_url from public.converse_rows where conversation_id = '${conv1}';`);
  assert.equal(r1[0].peer_avatar_url, 'everyone.jpg', 'Test 1: everyone visibility should show avatar');
  console.log('PASS Test 1: photo_visibility=everyone shows avatar');
  
  // Test 2: peer with photo_visibility = 'contacts' and they share a conversation -> avatar_url should be visible
  const r2 = await rows(`select peer_avatar_url from public.converse_rows where conversation_id = '${conv2}';`);
  assert.equal(r2[0].peer_avatar_url, 'contacts.jpg', 'Test 2: contacts visibility with shared conversation should show avatar');
  console.log('PASS Test 2: photo_visibility=contacts with shared conversation shows avatar');
  
  // Test 3: peer with photo_visibility = 'nobody' -> avatar_url should be null
  const r3 = await rows(`select peer_avatar_url from public.converse_rows where conversation_id = '${conv3}';`);
  assert.equal(r3[0].peer_avatar_url, null, 'Test 3: nobody visibility should hide avatar');
  console.log('PASS Test 3: photo_visibility=nobody hides avatar');
  
  // Test 4: Verify the RPC function also works (inherits from view)
  const r4 = await rows(`select peer_avatar_url from public.get_conversations_for_user() where conversation_id = '${conv3}';`);
  assert.equal(r4[0].peer_avatar_url, null, 'Test 4: RPC should also hide avatar for nobody');
  console.log('PASS Test 4: RPC inherits photo visibility fix');
  
  console.log('All tests passed!');
  
} catch (err) {
  console.error('Test failed:', err);
  process.exit(1);
}
