import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const run = (sql) => db.exec(sql);
const rows = async (sql) => (await db.query(sql)).rows;
const id = (n) => `30000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const a = id(1), b = id(2);
const assume = async (role, uid = '') =>
  run(`reset role; set role ${role}; select set_config('request.jwt.claim.sub','${uid}',false);`);

try {
  await run(read('./bro_fixture.sql'));
  // PGlite has no extension packages; gen_random_uuid() is built into PG 13+.
  const migration = read('../migrations/20261126000000_bro_discover_music.sql')
    .replace(/create extension if not exists [^;]+;/g, '');
  await run(migration);

  const grants = await rows(`
    select
      has_table_privilege('authenticated','public.discover_saved_videos','INSERT') as can_insert,
      has_table_privilege('anon','public.music_tracks','SELECT') as anon_reads_tracks,
      has_table_privilege('anon','public.discover_saved_videos','SELECT') as anon_reads_saves
  `);
  assert.equal(grants[0].can_insert, true);
  assert.equal(grants[0].anon_reads_tracks, true);
  assert.equal(grants[0].anon_reads_saves, true);

  await run(`insert into auth.users(id) values ('${a}'),('${b}')`);
  await assume('authenticated', a);
  // A saved reference may have no thumbnail; the client treats it as optional.
  await run(`insert into public.discover_saved_videos
    (user_id, external_video_id, title, creator_name, canonical_url)
    values ('${a}','vid-1','Video','Creator','https://www.youtube.com/watch?v=vid-1')`);
  await run(`insert into public.discover_interests(user_id, topic) values ('${a}','music')`);
  await run(`insert into public.discover_events(user_id, external_content_id, event_type)
    values ('${a}','vid-1','play')`);
  assert.equal((await rows('select * from public.discover_saved_videos')).length, 1);

  await assume('authenticated', b);
  assert.equal((await rows('select * from public.discover_saved_videos')).length, 0);
  assert.equal((await rows('select * from public.discover_interests')).length, 0);
  assert.equal((await rows('select * from public.discover_events')).length, 0);
  await assert.rejects(
    run(`insert into public.discover_saved_videos
      (user_id, external_video_id, title, creator_name, canonical_url)
      values ('${a}','vid-2','Video','Creator','https://example.com')`),
    /row-level security|violates row-level security/
  );

  await run(`reset role; insert into public.music_tracks
    (external_track_id, title, artist_name, availability_status)
    values ('track-1','Song','Artist','available')`);
  const trackId = (await rows(`select id from public.music_tracks where external_track_id='track-1'`))[0].id;

  await assume('authenticated', a);
  await run(`insert into public.music_favorites(user_id, track_id) values ('${a}','${trackId}')`);
  await run(`insert into public.music_history(user_id, track_id) values ('${a}','${trackId}')`);
  await run(`insert into public.music_events(user_id, track_id, event_type)
    values ('${a}','${trackId}','play')`);
  assert.equal((await rows('select * from public.music_favorites')).length, 1);
  assert.equal((await rows('select * from public.music_history')).length, 1);

  await assume('authenticated', b);
  assert.equal((await rows('select * from public.music_favorites')).length, 0);
  assert.equal((await rows('select * from public.music_history')).length, 0);
  assert.equal((await rows('select * from public.music_events')).length, 0);
  assert.equal((await rows('select * from public.music_tracks')).length, 1);

  await assume('anon');
  assert.equal((await rows('select * from public.music_tracks')).length, 1);
  assert.equal((await rows('select * from public.music_favorites')).length, 0);
  assert.equal((await rows('select * from public.discover_saved_videos')).length, 0);

  console.log('Discover and music RLS, grants and nullable thumbnails passed.');
} finally {
  await db.close();
}
