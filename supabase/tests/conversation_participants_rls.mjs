import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const migrationDirectory = new URL('../migrations/', import.meta.url);
const migrations = readdirSync(migrationDirectory).filter((name) => name.endsWith('.sql'));
const versions = migrations.map((name) => name.split('_', 1)[0]);
assert.equal(new Set(versions).size, versions.length, 'migration versions must be unique');
assert.ok(migrations.includes('20270126000001_fix_conversation_participants_rls.sql'));
assert.ok(migrations.includes('20270126000000_claim_push_sender_id.sql'));

const db = new PGlite();
const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const run = (sql) => db.exec(sql);
const rows = async (sql) => (await db.query(sql)).rows;
const id = (n) => `71000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const a = id(1), b = id(2), c = id(3), shared = id(10), separate = id(11);
const assume = (uid) => run(`reset role; set role authenticated; select set_config('request.jwt.claim.sub','${uid}',false);`);

try {
  await run(read('./bro_fixture.sql'));
  await run(`
    alter table public.conversation_participants enable row level security;
    grant usage on schema public to authenticated;
    grant select on public.conversation_participants to authenticated;
    insert into auth.users values ('${a}'), ('${b}'), ('${c}');
    insert into public.conversations values ('${shared}'), ('${separate}');
    insert into public.conversation_participants values
      ('${shared}','${a}'), ('${shared}','${b}'), ('${separate}','${c}');
  `);
  await run(read('../migrations/20261110000000_peer_identity_co_participants.sql'));
  await run(`drop policy "Members see co-participants" on public.conversation_participants;`);
  const migration = read('../migrations/20270126000001_fix_conversation_participants_rls.sql');
  await run(migration);
  await run(migration); // The same policy can be safely reapplied.

  await assume(a);
  assert.deepEqual((await rows(`select user_id from public.conversation_participants where conversation_id='${shared}' order by user_id`)).map((r) => r.user_id), [a, b]);
  assert.deepEqual(await rows(`select user_id from public.conversation_participants where conversation_id='${separate}'`), []);
  await assume(c);
  assert.deepEqual((await rows(`select user_id from public.conversation_participants where conversation_id='${separate}'`)).map((r) => r.user_id), [c]);
  assert.deepEqual(await rows(`select user_id from public.conversation_participants where conversation_id='${shared}'`), []);

  await run('reset role;');
  const policy = (await rows(`select qual from pg_policies where schemaname='public' and tablename='conversation_participants' and policyname='Users can view conversation participants'`))[0];
  assert.ok(policy.qual.includes('is_conversation_member'));
  console.log(`Conversation participant RLS and ${migrations.length} unique migration versions passed.`);
} finally {
  await db.close();
}
