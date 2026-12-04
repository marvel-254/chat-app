import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const run = (sql) => db.exec(sql);
const rows = async (sql) => (await db.query(sql)).rows;
const id = (n) => `30000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const userId = id(1);
const conversationId = id(10);
const messageId1 = id(100);
const messageId2 = id(101);
const messageId3 = id(102);
const messageId4 = id(103);

try {
  await run(read('./bro_fixture.sql'));
  
  // Add missing columns to the fixture tables
  await run(`
    alter table public.messages 
      add column expires_at timestamptz,
      add column reply_to_id uuid,
      add column content_format text default 'plaintext';
    alter table public.conversations 
      add column message_expiry interval default interval '0';
    create table public.profiles (id uuid primary key);
    insert into auth.users values ('${userId}');
    insert into public.profiles values ('${userId}');
    insert into public.conversations (id, message_expiry) values ('${conversationId}', interval '0');
    insert into public.conversation_participants (conversation_id, user_id) values ('${conversationId}', '${userId}');
  `);
  
  // Run the original migration to set up the trigger
  await run(read('../migrations/20261201120000_server_side_message_expiry.sql'));
  
  // Now run our fix migration
  await run(read('../migrations/20261215120000_fix_message_expiry_trigger.sql'));
  
  // Debug: check the trigger function
  const fn = await rows(`select prosrc from pg_proc where proname = 'set_message_expires_at';`);
  console.log('Trigger function source:', fn[0]?.prosrc?.substring(0, 500));
  
  // Test 1: conversation with zero expiry - expires_at should be null even if client provides one
  await run(`reset role;`);
  await run(`update public.conversations set message_expiry = interval '0' where id = '${conversationId}';`);
  await run(`insert into public.messages (id, conversation_id, sender_id, content, expires_at) values ('${messageId1}', '${conversationId}', '${userId}', 'test message', '2099-01-01 00:00:00+00');`);
  const r1 = await rows(`select expires_at from public.messages where id = '${messageId1}';`);
  assert.equal(r1[0].expires_at, null, 'Test 1: zero expiry should result in null expires_at');
  console.log('PASS Test 1: zero expiry results in null expires_at');
  
  // Test 2: conversation with valid expiry (24 hours) - expires_at should be now + 24h
  await run(`delete from public.messages;`);
  await run(`update public.conversations set message_expiry = interval '24 hours' where id = '${conversationId}';`);
  await run(`insert into public.messages (id, conversation_id, sender_id, content) values ('${messageId2}', '${conversationId}', '${userId}', 'test message');`);
  const r2 = await rows(`select expires_at from public.messages where id = '${messageId2}';`);
  assert.notEqual(r2[0].expires_at, null, 'Test 2: valid expiry should set expires_at');
  const expectedExpiry = new Date(Date.now() + 24 * 60 * 60 * 1000);
  const actualExpiry = new Date(r2[0].expires_at);
  const diffMinutes = Math.abs(expectedExpiry - actualExpiry) / (1000 * 60);
  assert.ok(diffMinutes < 2, `Test 2: expires_at should be ~24h from now, got ${actualExpiry}`);
  console.log('PASS Test 2: valid expiry sets expires_at to now + message_expiry');
  
  // Test 3: conversation with expiry > 365 days - drop CHECK constraint, set a >365d timer,
  // verify the trigger clamps the resulting message expiry, then restore the constraint.
  await run(`delete from public.messages;`);
  await run(`alter table public.conversations drop constraint if exists conversations_message_expiry_check;`);
  await run(`update public.conversations set message_expiry = interval '400 days' where id = '${conversationId}';`);
  await run(`insert into public.messages (id, conversation_id, sender_id, content) values ('${messageId3}', '${conversationId}', '${userId}', 'test message');`);
  const r3 = await rows(`select expires_at from public.messages where id = '${messageId3}';`);
  assert.notEqual(r3[0].expires_at, null, 'Test 3: expiry should be set');
  const maxExpiry = new Date(Date.now() + 365 * 24 * 60 * 60 * 1000);
  const actualExpiry3 = new Date(r3[0].expires_at);
  const diffDays3 = Math.abs(maxExpiry - actualExpiry3) / (1000 * 60 * 60 * 24);
  assert.ok(diffDays3 < 1, `Test 3: expires_at should be clamped to 365 days, got ${actualExpiry3}`);
  console.log('PASS Test 3: expiry > 365 days is clamped to 365 days');
  // Restore constraint
  await run(`update public.conversations set message_expiry = interval '0' where id = '${conversationId}';`);
  await run(`alter table public.conversations add constraint conversations_message_expiry_check check (message_expiry = interval '0' or (message_expiry >= interval '1 minute' and message_expiry <= interval '365 days'));`);
  
  // Test 4: client-provided expires_at should be overridden by conversation policy
  await run(`delete from public.messages;`);
  await run(`update public.conversations set message_expiry = interval '1 hour' where id = '${conversationId}';`);
  await run(`insert into public.messages (id, conversation_id, sender_id, content, expires_at) values ('${messageId4}', '${conversationId}', '${userId}', 'test message', '2099-01-01 00:00:00+00');`);
  const r4 = await rows(`select expires_at from public.messages where id = '${messageId4}';`);
  assert.notEqual(r4[0].expires_at, null, 'Test 4: expires_at should be set');
  const expectedExpiry4 = new Date(Date.now() + 60 * 60 * 1000);
  const actualExpiry4 = new Date(r4[0].expires_at);
  const diffMinutes4 = Math.abs(expectedExpiry4 - actualExpiry4) / (1000 * 60);
  assert.ok(diffMinutes4 < 2, `Test 4: client-provided expires_at should be overridden, got ${actualExpiry4}`);
  console.log('PASS Test 4: client-provided expires_at is overridden by conversation policy');
  
  console.log('All tests passed!');
  
} catch (err) {
  console.error('Test failed:', err);
  process.exit(1);
}
