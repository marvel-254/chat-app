import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const run = (sql) => db.exec(sql);
const rows = async (sql) => (await db.query(sql)).rows;

try {
  await run(read('./bro_fixture.sql'));
  await run(read('../migrations/20261129100000_youtube_discover_cache.sql'));
  await run(`
    insert into public.discover_provider_cache
      (cache_key, provider, payload, expires_at)
    values ('test-key', 'youtube', '{"videos":[]}'::jsonb, now() + interval '30 minutes')
  `);

  const rls = await rows(`
    select relrowsecurity as enabled from pg_class
    where oid = 'public.discover_provider_cache'::regclass
  `);
  assert.equal(rls[0].enabled, true);

  await run(`reset role; set role service_role;`);
  assert.equal((await rows('select * from public.discover_provider_cache')).length, 1);

  for (const role of ['authenticated', 'anon']) {
    await run(`reset role; set role ${role};`);
    let visible = 0;
    try {
      visible = (await rows('select * from public.discover_provider_cache')).length;
    } catch (_) {
      // A missing table grant is an even stronger denial than empty RLS rows.
      visible = 0;
    }
    assert.equal(visible, 0, `${role} must not read provider cache rows`);
    await assert.rejects(
      run(`insert into public.discover_provider_cache
        (cache_key, payload, expires_at)
        values ('client-key', '{}'::jsonb, now() + interval '1 hour')`),
      /row-level security|permission denied/,
    );
  }

  console.log('YouTube provider cache is service-role only and RLS protected.');
} finally {
  await db.close();
}
