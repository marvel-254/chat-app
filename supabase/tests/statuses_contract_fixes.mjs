import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const run = (sql) => db.exec(sql);
const rows = async (sql) => (await db.query(sql)).rows;
const id = (n) => `84000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const alice = id(1), bob = id(2), carol = id(3);
const pending = id(10), accepted = id(11);
const statusInsert = id(20), statusClose = id(21), statusEveryone = id(22);
const statusExpired = id(23), statusFollower = id(24), statusFuture = id(26);
const statusBorrowedMedia = id(27);
const as = (role, uid = '') => run(
  `reset role; set role ${role}; select set_config('request.jwt.claim.sub','${uid}',false);`,
);
const visible = async (status, uid) => {
  await as('authenticated', uid);
  return (await rows(`select public.status_visible_to('${status}') as allowed`))[0].allowed;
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
    create publication supabase_realtime;
    create schema storage;
    create table storage.buckets(
      id text primary key, name text, public boolean,
      file_size_limit bigint, allowed_mime_types text[]
    );
    create table storage.objects(
      id uuid primary key default gen_random_uuid(), bucket_id text, name text
    );
    alter table storage.objects enable row level security;
    create function storage.foldername(name text) returns text[]
      language sql immutable as $$ select string_to_array(name, '/') $$;

    create table public.statuses(
      id uuid primary key default gen_random_uuid(),
      user_id uuid not null references auth.users(id) on delete cascade,
      content text, media_path text, mood text,
      privacy text not null default 'contacts'
        check (privacy in ('everyone','contacts','followers','close_friends')),
      created_at timestamptz not null default now(),
      expires_at timestamptz not null default now() + interval '24 hours',
      background_style text, background_color text, text_align text,
      media_type text, media_scale double precision not null default 1,
      media_offset_x double precision not null default 0,
      media_offset_y double precision not null default 0,
      check (content is not null or media_path is not null or mood is not null)
    );
    alter table public.statuses enable row level security;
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
    create table public.user_follows(
      follower_id uuid, followed_id uuid, primary key(follower_id,followed_id)
    );
    create table public.close_friend_members(
      owner_id uuid, friend_id uuid, primary key(owner_id,friend_id)
    );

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
    create function public.shares_conversation(a uuid, b uuid)
    returns boolean language sql stable security definer set search_path='' as $$
      select (auth.uid() is null or a = auth.uid()) and (
        coalesce(a = b and a is not null, false)
        or exists (
          select 1 from public.conversation_participants x
          join public.conversation_participants y
            on y.conversation_id = x.conversation_id and y.user_id = b
          where x.user_id = a and (
            not public.is_direct_message_conversation(x.conversation_id)
            or not exists (select 1 from public.dm_message_requests r
              where r.conversation_id = x.conversation_id and r.status <> 'accepted')
          )
        )
      );
    $$;

    insert into auth.users values ('${alice}'), ('${bob}'), ('${carol}');
    insert into public.conversation_participants values
      ('${pending}','${alice}'), ('${pending}','${bob}'),
      ('${accepted}','${alice}'), ('${accepted}','${carol}');
    insert into public.dm_message_requests values
      ('${pending}','${alice}','${bob}','pending'),
      ('${accepted}','${alice}','${carol}','accepted');
    insert into public.close_friend_members values ('${alice}','${carol}');
    insert into public.user_follows values ('${bob}','${alice}');

    grant usage on schema auth, storage, public to anon, authenticated, service_role;
    grant all on all tables in schema public to authenticated, service_role;
    grant all on storage.objects, storage.buckets to authenticated, service_role;
  `);

  // Apply the real lifetime/view/reaction/storage migrations in their original
  // order. The 20270125 trigger intentionally remains present until the fix.
  await run(read('../migrations/20261203010000_enforce_status_lifetime.sql'));
  await run(read('../migrations/20261116000000_status_views.sql'));
  await run(read('../migrations/20261203020000_validate_status_views.sql'));
  await run(read('../migrations/20261216000000_status_reactions.sql'));
  await run(read('../migrations/20261203000000_status_media_private_bucket.sql'));
  await run(read('../migrations/20270125000000_fix_expires_at_server_time.sql'));
  await run(`grant all on all tables in schema public to authenticated, service_role;`);
  await run(read('../migrations/20270129000002_statuses_contract_fixes.sql'));
  await run(read('../migrations/20270129000002_statuses_contract_fixes.sql'));

  // A real authenticated insert now succeeds and receives the authoritative
  // 48-hour lifetime; the obsolete expires_in trigger is gone.
  await as('authenticated', alice);
  const inserted = (await rows(`
    insert into public.statuses(id,user_id,content,privacy,image_description)
    values ('${statusInsert}','${alice}','hello','everyone','alt text')
    returning id,created_at,expires_at,image_description
  `))[0];
  assert.equal(inserted.image_description, 'alt text');
  assert.equal(
    new Date(inserted.expires_at).getTime() - new Date(inserted.created_at).getTime(),
    48 * 60 * 60 * 1000,
  );
  assert.equal((await rows(`select tgname from pg_trigger
    where tgrelid='public.statuses'::regclass and not tgisinternal`)).some(
    (t) => t.tgname === 'set_status_expires_at_trigger'), false);

  const spoofedTimestamp = (await rows(`
    insert into public.statuses(
      id,user_id,content,privacy,created_at,expires_at
    ) values (
      '${statusFuture}','${alice}','future','everyone',
      '2099-01-01T00:00:00Z','2099-01-03T00:00:00Z'
    ) returning created_at,expires_at
  `))[0];
  assert.ok(new Date(spoofedTimestamp.created_at).getTime() < Date.now() + 60000);
  assert.equal(
    new Date(spoofedTimestamp.expires_at).getTime() -
      new Date(spoofedTimestamp.created_at).getTime(),
    48 * 60 * 60 * 1000,
  );

  // Close friends can view, react, and read private media; other users cannot.
  await as('postgres');
  await run(`
    insert into public.statuses(id,user_id,content,privacy,media_path)
    values ('${statusClose}','${alice}','close','close_friends','${alice}/close.jpg'),
           ('${statusEveryone}','${alice}','public','everyone',null),
           ('${statusExpired}','${alice}','old','everyone',null),
           ('${statusFollower}','${alice}','followers','followers',null);
    update public.statuses set expires_at=now()-interval '1 hour'
      where id='${statusExpired}';
    insert into storage.objects(bucket_id,name)
      values ('status-media','${alice}/close.jpg');
  `);
  assert.equal(await visible(statusClose, carol), true);
  assert.equal(await visible(statusClose, bob), false);
  assert.equal(await visible(statusEveryone, bob), true);
  assert.equal(await visible(statusFollower, bob), true);
  assert.equal(await visible(statusFollower, carol), false);
  assert.equal(await visible(statusExpired, bob), false);

  await as('authenticated', carol);
  await run(`insert into public.status_views(status_id,viewer_id)
    values ('${statusClose}','${carol}')
    on conflict (status_id,viewer_id) do nothing`);
  await run(`insert into public.status_views(status_id,viewer_id)
    values ('${statusClose}','${carol}')
    on conflict (status_id,viewer_id) do nothing`);
  assert.equal((await rows(`select count(*)::int n from public.status_views
    where status_id='${statusClose}' and viewer_id='${carol}'`))[0].n, 1);
  await run(`insert into public.status_reactions(status_id,user_id,emoji)
    values ('${statusClose}','${carol}','❤️')`);
  await run(`insert into public.status_reactions(status_id,user_id,emoji)
    values ('${statusClose}','${carol}','👍')
    on conflict (status_id,user_id) do update set emoji=excluded.emoji`);
  assert.equal((await rows(`select count(*)::int n from storage.objects
    where name='${alice}/close.jpg'`))[0].n, 1);

  await as('authenticated', bob);
  await assert.rejects(
    () => run(`insert into public.status_views(status_id,viewer_id)
      values ('${statusClose}','${bob}')`),
    /status_not_in_audience|row-level security/,
  );
  await assert.rejects(
    () => run(`insert into public.status_reactions(status_id,user_id,emoji)
      values ('${statusClose}','${bob}','❤️')`),
    /row-level security/,
  );
  assert.equal((await rows(`select count(*)::int n from storage.objects
    where name='${alice}/close.jpg'`))[0].n, 0);

  // A status row cannot be used to borrow another owner's private object.
  await run(`insert into public.statuses(
    id,user_id,content,privacy,media_path
  ) values (
    '${statusBorrowedMedia}','${bob}','borrowed','everyone','${alice}/close.jpg'
  )`);
  assert.equal((await rows(`select count(*)::int n from storage.objects
    where name='${alice}/close.jpg'`))[0].n, 0);

  // Pending contacts do not inherit contact access until acceptance; blocks
  // override even an everyone-visible status.
  assert.equal(await visible(statusEveryone, bob), true);
  await as('postgres');
  await run(`insert into public.blocked_users values ('${bob}','${alice}')`);
  assert.equal(await visible(statusEveryone, bob), false);
  await as('postgres');
  await run(`delete from public.blocked_users`);
  const contactStatus = id(25);
  await run(`insert into public.statuses(id,user_id,content,privacy)
    values ('${contactStatus}','${alice}','contacts','contacts')`);
  assert.equal(await visible(contactStatus, bob), false);
  await as('postgres');
  await run(`update public.dm_message_requests set status='accepted'
    where conversation_id='${pending}'`);
  assert.equal(await visible(contactStatus, bob), true);

  // Owners retain read access to their own history, while anonymous and
  // administrative privileges are removed.
  await as('authenticated', alice);
  assert.equal((await rows(`select id from public.statuses where id='${statusExpired}'`)).length, 1);
  const privileges = (await rows(`
    select
      has_table_privilege('anon','public.statuses','SELECT') as anon_select,
      has_table_privilege('authenticated','public.statuses','TRUNCATE') as auth_truncate,
      has_table_privilege('authenticated','public.statuses','UPDATE') as status_update,
      has_table_privilege('authenticated','public.status_views','INSERT') as view_insert,
      has_function_privilege('anon','public.status_visible_to(uuid)','EXECUTE') as anon_execute
  `))[0];
  assert.deepEqual(privileges, {
    anon_select: false,
    auth_truncate: false,
    status_update: false,
    view_insert: true,
    anon_execute: false,
  });

  console.log('statuses_contract_fixes: all migration & RLS assertions passed');
} finally {
  await db.close();
}
