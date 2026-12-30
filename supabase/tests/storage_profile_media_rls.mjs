import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const run = (sql) => db.exec(sql);
const rows = async (sql) => (await db.query(sql)).rows;
const id = (n) => `84100000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const alice = id(1), bob = id(2), carol = id(3);
const as = (role, uid = '') => run(
  `reset role; set role ${role}; select set_config('request.jwt.claim.sub','${uid}',false);`,
);
const visibleNames = async (uid, bucket) => {
  await as('authenticated', uid);
  return (await rows(
    `select name from storage.objects where bucket_id='${bucket}' order by name`,
  )).map((row) => row.name);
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

    create table public.profiles(
      id uuid primary key, photo_visibility text not null
    );
    alter table public.profiles enable row level security;
    create view public.visible_profiles as
      select id, photo_visibility from public.profiles;
    create function public.shares_conversation(a uuid, b uuid)
    returns boolean language sql stable security definer set search_path='' as $$
      select (a='${alice}' and b='${carol}')
          or (a='${carol}' and b='${alice}');
    $$;

    insert into auth.users values ('${alice}'), ('${bob}'), ('${carol}');
    insert into public.profiles values
      ('${alice}','nobody'), ('${bob}','everyone'), ('${carol}','contacts');
    insert into storage.objects(bucket_id,name) values
      ('profile-media','${alice}/private.jpg'),
      ('profile-media','${bob}/public.jpg'),
      ('profile-media','${carol}/contact.jpg'),
      ('post-media','${alice}/post.jpg'),
      ('status-media','${alice}/status.jpg');

    grant usage on schema auth, storage, public to authenticated;
    grant select on storage.objects to authenticated;
    grant select (id) on public.profiles to authenticated;
    grant select on public.visible_profiles to authenticated;
    grant execute on function public.shares_conversation(uuid,uuid)
      to authenticated;

    -- This is the policy shape introduced by 20270116000000. In production
    -- authenticated has SELECT(id), but not SELECT(photo_visibility), on
    -- profiles. Permissive storage policies can therefore fail even when the
    -- requested row belongs to another bucket.
    create policy "Users read visible profile media"
    on storage.objects for select to authenticated
using (
      bucket_id = 'profile-media'
      and exists (
        select 1 from public.profiles p
        where p.id = ((storage.foldername(name))[1])::uuid
          and (
            p.id = (select auth.uid())
            or p.photo_visibility = 'everyone'
            or (p.photo_visibility = 'contacts'
                and public.shares_conversation((select auth.uid()), p.id))
          )
      )
    );
    create policy "Read post media" on storage.objects
      for select to authenticated using (bucket_id = 'post-media');
    create policy "Read status media" on storage.objects
      for select to authenticated using (bucket_id = 'status-media');
  `);

  // Reproduce the production failure before applying the forward fix.
  await as('authenticated', alice);
  await assert.rejects(
    () => rows(`select name from storage.objects where bucket_id='profile-media'`),
    /permission denied/i,
  );
  await assert.rejects(
    () => rows(`select name from storage.objects where bucket_id='post-media'`),
    /permission denied/i,
  );

  await as('postgres');
  const migration = read('../migrations/20270131000000_fix_profile_media_storage_rls.sql');
  await run(migration);
  await run(migration); // The deployment gate may retry an idempotent migration.

  const privileges = (await rows(`
    select
      has_table_privilege('authenticated','public.profiles','SELECT') as table_select,
      has_column_privilege('authenticated','public.profiles','id','SELECT') as id_select,
      has_column_privilege('authenticated','public.profiles','photo_visibility','SELECT') as visibility_select
  `))[0];
  assert.deepEqual(privileges, {
    table_select: false,
    id_select: true,
    visibility_select: false,
  });

  // The same authenticated Storage path now works for posts and statuses.
  assert.deepEqual(await visibleNames(alice, 'post-media'), [`${alice}/post.jpg`]);
  assert.deepEqual(await visibleNames(alice, 'status-media'), [`${alice}/status.jpg`]);

  // Profile media keeps its original audience rules; no broad profiles grant
  // or public bucket was introduced to make the error disappear.
  assert.deepEqual(await visibleNames(alice, 'profile-media'), [
    `${alice}/private.jpg`, `${bob}/public.jpg`, `${carol}/contact.jpg`,
  ].sort());
  assert.deepEqual(await visibleNames(bob, 'profile-media'), [`${bob}/public.jpg`]);
  assert.deepEqual(await visibleNames(carol, 'profile-media'), [
    `${bob}/public.jpg`, `${carol}/contact.jpg`,
  ].sort());

  console.log('storage_profile_media_rls: all migration & RLS assertions passed');
} finally {
  await db.close();
}
