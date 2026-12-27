import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const run = (sql) => db.exec(sql);
const rows = async (sql) => (await db.query(sql)).rows;
const id = (n) => `83000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const a = id(1), b = id(2), c = id(3);
const pending = id(10), accepted = id(11), declined = id(12), group = id(13);
const message = id(30), history = id(31);
const as = (role, uid = '') => run(
  `reset role; set role ${role}; select set_config('request.jwt.claim.sub','${uid}',false);`,
);
const canShare = async (conversation, uid) => {
  await as('authenticated', uid);
  return (await rows(`select public.can_share_conversation_files('${conversation}') as allowed`))[0].allowed;
};

try {
  await run(`
    create role anon;
    create role authenticated;
    create role service_role bypassrls;
    create schema auth;
    create table auth.users(id uuid primary key);
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
    $$;
    create schema storage;
    create table storage.objects(
      id uuid primary key default gen_random_uuid(), bucket_id text, name text
    );
    alter table storage.objects enable row level security;
    create function storage.foldername(name text) returns text[]
      language sql immutable as $$ select string_to_array(name, '/') $$;

    create table public.conversations(id uuid primary key);
    create table public.conversation_participants(
      conversation_id uuid, user_id uuid, primary key(conversation_id,user_id)
    );
    create table public.conversation_participants_extra(
      conversation_id uuid, circle_id uuid
    );
    create table public.group_conversations(
      group_id uuid, conversation_id uuid, primary key(group_id,conversation_id)
    );
    create table public.blocked_users(blocker_id uuid, blocked_id uuid);
    create table public.dm_message_requests(
      conversation_id uuid primary key, sender_id uuid, recipient_id uuid,
      status text not null, recipient_hidden boolean not null default false
    );
    create table public.friendship_photos(
      id uuid primary key, conversation_id uuid, object_path text
    );
    create table public.messages(
      id uuid primary key, conversation_id uuid, sender_id uuid, content text
    );
    create table public.scheduled_messages(id uuid primary key);
    create table public.message_hides(id uuid primary key);
    create table public.message_reads(id uuid primary key);

    create function public.is_direct_message_conversation(p_conversation_id uuid)
    returns boolean language sql stable security definer set search_path='' as $$
      select p_conversation_id is not null
        and not exists (select 1 from public.group_conversations gc
          where gc.conversation_id = p_conversation_id)
        and (select count(*) from public.conversation_participants cp
          where cp.conversation_id = p_conversation_id) = 2
        and not exists (select 1 from public.conversation_participants_extra cpe
          where cpe.conversation_id = p_conversation_id and cpe.circle_id is not null);
    $$;

    insert into auth.users values ('${a}'), ('${b}'), ('${c}');
    insert into public.conversations values
      ('${pending}'), ('${accepted}'), ('${declined}'), ('${group}');
    insert into public.conversation_participants values
      ('${pending}','${a}'), ('${pending}','${b}'),
      ('${accepted}','${a}'), ('${accepted}','${c}'),
      ('${declined}','${a}'), ('${declined}','${b}'),
      ('${group}','${a}'), ('${group}','${b}'), ('${group}','${c}');
    insert into public.group_conversations values ('99999999-9999-4999-8999-999999999999','${group}');
    insert into public.dm_message_requests values
      ('${pending}','${a}','${b}','pending'),
      ('${accepted}','${a}','${c}','accepted'),
      ('${declined}','${a}','${b}','declined');
    insert into public.messages values
      ('${message}','${accepted}','${a}','before');

    grant usage on schema auth, storage, public to anon, authenticated, service_role;
    grant all on all tables in schema public to authenticated, service_role;
    grant all on storage.objects to authenticated, service_role;
  `);
  await run(read('../migrations/20270129000000_chat_storage_authorization.sql'));
  await run(read('../migrations/20270129000000_chat_storage_authorization.sql'));

  // The missing-table recovery keeps edit history participant-readable and
  // sender-only writable, rather than merely making the migration succeed.
  await as('authenticated', a);
  await run(`insert into public.message_edit_history
    (id,message_id,previous_content,new_content)
    values ('${history}','${message}','before','after')`);
  await as('authenticated', c);
  assert.equal((await rows(`select previous_content,new_content
    from public.message_edit_history where id='${history}'`))[0].new_content, 'after');
  await assert.rejects(
    () => run(`insert into public.message_edit_history
      (message_id,previous_content,new_content)
      values ('${message}','bad','bad')`),
    /row-level security/,
  );
  await as('authenticated', b);
  assert.equal((await rows(`select id from public.message_edit_history
    where id='${history}'`)).length, 0);

  // Pending request: sender may attach the first file, recipient may not.
  assert.equal(await canShare(pending, a), true);
  assert.equal(await canShare(pending, b), false);
  await as('authenticated', a);
  await run(`insert into storage.objects(bucket_id,name)
    values ('chat-files','${pending}/${a}/first.jpg')`);
  assert.equal((await rows(`select count(*)::int n from storage.objects
    where name='${pending}/${a}/first.jpg'`))[0].n, 1);
  await as('authenticated', b);
  await assert.rejects(
    () => run(`insert into storage.objects(bucket_id,name)
      values ('chat-files','${pending}/${b}/second.jpg')`),
    /row-level security/,
  );
  assert.equal((await rows(`select count(*)::int n from storage.objects
    where name='${pending}/${a}/first.jpg'`))[0].n, 0);

  // Acceptance opens sharing to the recipient; declining closes both sides.
  await as('postgres');
  await run(`update public.dm_message_requests set status='accepted'
    where conversation_id='${pending}'`);
  assert.equal(await canShare(pending, b), true);
  await as('authenticated', b);
  await run(`insert into storage.objects(bucket_id,name)
    values ('chat-files','${pending}/${b}/accepted.jpg')`);
  await as('postgres');
  await run(`update public.dm_message_requests set status='declined'
    where conversation_id='${declined}'`);
  assert.equal(await canShare(declined, a), false);
  assert.equal(await canShare(declined, b), false);

  // Blocks are bidirectional even for an accepted direct conversation.
  await as('postgres');
  await run(`insert into public.blocked_users values ('${b}','${a}')`);
  assert.equal(await canShare(pending, a), false);
  assert.equal(await canShare(pending, b), false);
  await run(`delete from public.blocked_users`);

  // Groups retain membership-based sharing, and malformed keys fail closed.
  assert.equal(await canShare(group, c), true);
  await as('postgres');
  await run(`insert into storage.objects(bucket_id,name)
    values ('chat-files','not-a-uuid/${a}/bad.jpg')`);
  await as('authenticated', a);
  assert.equal((await rows(`select count(*)::int n from storage.objects
    where name='not-a-uuid/${a}/bad.jpg'`))[0].n, 0);

  // Timeline deletion follows the same pending-request rule.
  await as('postgres');
  await run(`update public.dm_message_requests set status='pending'
    where conversation_id='${pending}'`);
  await run(`insert into public.friendship_photos values
    ('99999999-9999-4999-8999-999999999998','${pending}','${pending}/${a}/first.jpg')`);
  await as('authenticated', b);
  await assert.rejects(
    () => rows(`select public.delete_friendship_photo('99999999-9999-4999-8999-999999999998')`),
    /not allowed to share files|row-level security/i,
  );
  await as('authenticated', a);
  assert.equal((await rows(
    `select public.delete_friendship_photo('99999999-9999-4999-8999-999999999998') as path`,
  ))[0].path, `${pending}/${a}/first.jpg`);

  // Administrative and anonymous table privileges are removed without
  // removing the DML needed by the client.
  const privileges = (await rows(`
    select
      has_table_privilege('anon','public.messages','SELECT') as anon_select,
      has_table_privilege('authenticated','public.messages','TRUNCATE') as auth_truncate,
      has_table_privilege('authenticated','public.conversation_participants','UPDATE') as participant_update,
      has_table_privilege('authenticated','public.messages','UPDATE') as message_update,
      has_table_privilege('authenticated','public.dm_message_requests','SELECT') as request_select
  `))[0];
  assert.deepEqual(privileges, {
    anon_select: false,
    auth_truncate: false,
    participant_update: false,
    message_update: true,
    request_select: false,
  });

  console.log('chat_storage_authorization: all migration & RLS assertions passed');
} finally {
  await db.close();
}
