import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const run = (sql) => db.exec(sql);
const rows = async (sql) => (await db.query(sql)).rows;
const user = '40000000-0000-4000-8000-000000000001';

try {
  await run(read('./bro_fixture.sql'));
  const base = read('../migrations/20261126000000_bro_discover_music.sql')
    .replace(/create extension if not exists [^;]+;/g, '');
  await run(base);
  await run(read('../migrations/20261129120000_music_library_tracks.sql'));
  await run(read('../migrations/20261130100000_music_multi_provider.sql'));
  await run(`insert into auth.users(id) values ('${user}')`);
  await run(`reset role; set role authenticated; select set_config('request.jwt.claim.sub','${user}',false);`);

  const resolve = async (provider) => {
    const result = await rows(`
      select public.ensure_music_track(
        'shared-id', 'Song', 'Artist', null, null, 120, '${provider}'
      ) as id
    `);
    return result[0].id;
  };

  // The same upstream id is valid in several catalogues.
  const audius = await resolve('audius');
  const deezer = await resolve('deezer');
  const itunes = await resolve('itunes');
  assert.notEqual(audius, deezer);
  assert.notEqual(audius, itunes);
  assert.notEqual(deezer, itunes);
  assert.equal(await resolve('deezer'), deezer);

  const providers = (await rows(`
    select provider from public.music_tracks
    where external_track_id = 'shared-id' order by provider
  `)).map((row) => row.provider);
  assert.deepEqual(providers, ['audius', 'deezer', 'itunes']);

  // Installed clients still call the six-argument Audius signature.
  const legacy = await rows(`
    select public.ensure_music_track(
      'legacy-id', 'Old song', 'Artist', null, null, 90
    ) as id
  `);
  const legacyProvider = (await rows(`
    select provider from public.music_tracks where id = '${legacy[0].id}'
  `))[0].provider;
  assert.equal(legacyProvider, 'audius');

  const index = await rows(`
    select indexdef from pg_indexes
    where schemaname = 'public'
      and indexname = 'idx_music_tracks_provider_external_unique'
  `);
  assert.match(index[0].indexdef, /\(provider, external_track_id\)/);

  await run(`reset role;`);
  await assert.rejects(
    run(`
      insert into public.music_tracks
        (external_track_id, provider, title, artist_name, availability_status)
      values ('shared-id', 'deezer', 'Duplicate', 'Artist', 'available')
    `),
    /duplicate key|unique constraint/,
  );

  console.log('Music library tracks are unique per provider and RPC accepts a provider.');
} finally {
  await db.close();
}
