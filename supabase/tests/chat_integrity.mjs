import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const run = (sql) => db.exec(sql);
const rows = async (sql) => (await db.query(sql)).rows;
const id = (n) => `21000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const a = id(1), b = id(2), c = id(3);
const dm1 = id(10), dm2 = id(11), dm3 = id(12), other = id(13);
const source = id(20);

const as = async (role, uid = '') => run(
  `reset role; set role ${role}; select set_config('request.jwt.claim.sub','${uid}',false);`
);

try {
  await run(read('./bro_fixture.sql'));
  await run(`
    alter table public.messages
      alter column id set default gen_random_uuid(),
      add column created_at timestamptz not null default now(),
      add column content_format text not null default 'legacy_unversioned',
      add column reply_to_id uuid,
      add column expires_at timestamptz,
      add column forward_from_id uuid;
    insert into auth.users values ('${a}'), ('${b}'), ('${c}');
    insert into conversations values ('${dm1}'), ('${dm2}'), ('${dm3}'), ('${other}');
    insert into conversation_participants values
      ('${dm1}','${a}'), ('${dm1}','${b}'),
      ('${dm2}','${a}'), ('${dm2}','${b}'),
      ('${dm3}','${a}'), ('${dm3}','${c}'),
      ('${other}','${b}'), ('${other}','${c}');
    insert into public.messages(id, conversation_id, sender_id, content, content_format, reply_to_id, created_at)
    values ('${source}','${dm1}','${a}','hello @b',
            'cipher_v2','${source}', now() - interval '1 minute');
  `);

  await run(read('../migrations/20261222000000_forward_messages.sql'));
  await run(read('../migrations/20261223000000_forward_message_hardening.sql'));
  await run(`
    grant usage on schema public to authenticated;
    grant select, insert, update, delete on public.messages,
      public.conversation_participants, public.blocked_users to authenticated;
  `);

  // The caller-controlled sender overload is gone.
  await as('authenticated', a);
  await assert.rejects(
    rows(`select public.forward_message('${source}', '${dm2}', '${b}')`),
    /does not exist/i
  );

  // Forwarding derives the sender from auth.uid(), preserves format/content,
  // drops the reply chain, and links to the original message.
  const forwarded = (await rows(
    `select public.forward_message('${source}', '${dm2}') id`
  ))[0].id;
  assert.ok(forwarded);
  const copy = (await rows(
    `select sender_id, conversation_id, content, content_format,
            reply_to_id, forward_from_id
       from public.messages where id='${forwarded}'`
  ))[0];
  assert.equal(copy.sender_id, a);
  assert.equal(copy.conversation_id, dm2);
  assert.equal(copy.content, 'hello @b');
  assert.equal(copy.content_format, 'cipher_v2');
  assert.equal(copy.reply_to_id, null);
  assert.equal(copy.forward_from_id, source);

  // A non-member cannot use a target conversation, and a block is enforced.
  await assert.rejects(
    rows(`select public.forward_message('${source}', '${other}')`),
    /not a participant/i
  );
  await as('postgres');
  await run(`insert into blocked_users values ('${b}','${a}')`);
  await as('authenticated', a);
  await assert.rejects(
    rows(`select public.forward_message('${source}', '${dm2}')`),
    /cannot forward/i
  );
  await as('authenticated', c);
  await assert.rejects(
    rows(`select public.forward_message('${source}', '${dm3}')`),
    /source message not found/i
  );

  // Scheduled messages validate ownership, membership, blocks and replies.
  await as('postgres');
  await run(`delete from public.blocked_users`);
  await run(read('../migrations/20261114030000_scheduled_messages.sql'));
  await run(read('../migrations/20261223010000_scheduled_message_validation.sql'));
  await run(`
    grant select, insert, delete on public.scheduled_messages to authenticated;
    insert into public.messages(id, conversation_id, sender_id, content)
    values ('${id(21)}','${dm1}','${b}','reply target');
  `);
  await as('authenticated', a);
  const scheduledId = (await rows(`
    insert into public.scheduled_messages
      (sender_id, conversation_id, content, reply_to_id, scheduled_at)
    values ('${a}','${dm1}','later','${id(21)}', now() + interval '1 hour')
    returning id
  `))[0].id;
  assert.ok(scheduledId);

  await assert.rejects(
    rows(`
      insert into public.scheduled_messages
        (sender_id, conversation_id, content, scheduled_at)
      values ('${b}','${dm1}','spoof', now() + interval '1 hour')
    `),
    /sender must be|row-level security/i
  );
  await assert.rejects(
    rows(`
      insert into public.scheduled_messages
        (sender_id, conversation_id, content, scheduled_at)
      values ('${a}','${other}','wrong chat', now() + interval '1 hour')
    `),
    /not a participant/i
  );
  await assert.rejects(
    rows(`
      insert into public.scheduled_messages
        (sender_id, conversation_id, content, reply_to_id, scheduled_at)
      values ('${a}','${dm2}','wrong reply','${id(21)}', now() + interval '1 hour')
    `),
    /reply must be in the same conversation/i
  );
  await as('postgres');
  await run(`insert into public.blocked_users values ('${b}','${a}')`);
  await as('authenticated', a);
  await assert.rejects(
    rows(`
      insert into public.scheduled_messages
        (sender_id, conversation_id, content, scheduled_at)
      values ('${a}','${dm2}','blocked', now() + interval '1 hour')
    `),
    /cannot message this user/i
  );

  // Either friend can remove a shared timeline photo; outsiders cannot.
  await as('postgres');
  await run(`
    create table public.friendship_photos (
      id uuid primary key,
      owner_id uuid not null,
      conversation_id uuid not null,
      object_path text not null
    );
    grant select on public.friendship_photos to authenticated;
    insert into public.friendship_photos values
      ('${id(30)}','${a}','${dm1}','chat-files/shared.jpg');
  `);
  await run(read('../migrations/20261223020000_friendship_photo_delete.sql'));
  await as('authenticated', b);
  const path = (await rows(
    `select public.delete_friendship_photo('${id(30)}') path`
  ))[0].path;
  assert.equal(path, 'chat-files/shared.jpg');
  assert.equal((await rows(
    `select count(*)::int count from public.friendship_photos where id='${id(30)}'`
  ))[0].count, 0);

  await as('postgres');
  await run(`insert into public.friendship_photos values
    ('${id(31)}','${b}','${other}','chat-files/private.jpg')`);
  await as('authenticated', a);
  await assert.rejects(
    rows(`select public.delete_friendship_photo('${id(31)}')`),
    /not a participant/i
  );

  console.log('Forward security, scheduled validation and timeline photo deletion passed.');
} catch (error) {
  console.error(error.stack ?? error, error.code ?? '', error.detail ?? '');
  process.exitCode = 1;
} finally {
  await db.close();
}
