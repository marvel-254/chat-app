import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const run = (sql) => db.exec(sql);
const rows = async (sql) => (await db.query(sql)).rows;
const as = (uid) => run(
  `reset role; set role authenticated; select set_config('request.jwt.claim.sub','${uid}',false);`
);

const alice = '11111111-1111-4111-8111-111111111111';
const bob = '22222222-2222-4222-8222-222222222222';
const carol = '33333333-3333-4333-8333-333333333333';
const postA = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const commentA = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const replyA = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';

try {
  // Minimal Supabase-like schema that the two Posts migrations depend on.
  await run(`
    create role anon;
    create role authenticated;
    create role service_role;
    create schema auth;
    create schema storage;
    create table auth.users(id uuid primary key);
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
    $$;
    grant usage on schema auth, storage to anon, authenticated;
    create publication supabase_realtime;

    create table storage.buckets(
      id text primary key, name text, public boolean,
      file_size_limit bigint, allowed_mime_types text[]
    );
    create table storage.objects(
      id uuid primary key default gen_random_uuid(),
      bucket_id text, name text
    );
    create or replace function storage.foldername(name text)
      returns text[] language sql immutable as $$
        select string_to_array(name, '/')
      $$;
    alter table storage.objects enable row level security;
    grant all on storage.objects, storage.buckets to authenticated;

    create table public.profiles(id uuid primary key references auth.users(id),
      username text, display_name text, avatar_url text, avatar_config jsonb);
    create view public.visible_profiles as
      select id, username, display_name, avatar_url, avatar_config
      from public.profiles;
    create table public.user_follows(
      follower_id uuid references auth.users(id),
      followed_id uuid references auth.users(id),
      primary key(follower_id, followed_id));
    create table public.close_friend_members(
      owner_id uuid references auth.users(id),
      friend_id uuid references auth.users(id),
      primary key(owner_id, friend_id));
    create table public.blocked_users(
      blocker_id uuid references auth.users(id),
      blocked_id uuid references auth.users(id),
      primary key(blocker_id, blocked_id));
    create table public.user_reports(
      id uuid primary key default gen_random_uuid(),
      reporter_id uuid references auth.users(id),
      reported_id uuid references auth.users(id),
      reason text not null, details text);
    create table public.conversations(id uuid primary key);
    create table public.bro_notification_events(
      id uuid primary key default gen_random_uuid(),
      user_id uuid not null references auth.users(id) on delete cascade,
      category text not null check(category in ('dm','group','mention','call','social')),
      kind text not null,
      conversation_id uuid references public.conversations(id) on delete cascade,
      source_id uuid,
      actor_id uuid references auth.users(id) on delete set null,
      occurred_at timestamptz not null default now(),
      delivered bool not null default false,
      dismissed bool not null default false,
      read_at timestamptz,
      group_key text,
      created_at timestamptz not null default now()
    );
    insert into auth.users(id) values ('${alice}'), ('${bob}'), ('${carol}');
    insert into public.profiles(id, username, display_name, avatar_config) values
      ('${alice}', 'alice', 'Alice', null),
      ('${bob}', 'bob', 'Bob', '{"enabled":true,"preset":"cat"}'::jsonb),
      ('${carol}', 'carol', 'Carol', null);
    grant all on all tables in schema public to authenticated;
    grant usage, create on schema public to authenticated;
  `);

  // Apply both the shipped MVP migration and the upgrade migration.
  await run(read('../migrations/20270103000000_bro_posts.sql'));
  await run(read('../migrations/20270104000000_posts_upgrade.sql'));
  // Supabase grants table privileges to authenticated by default.
  await run(`grant all on all tables in schema public to authenticated;`);
  await run(read('../migrations/20270129000001_posts_contract_hardening.sql'));
  await run(read('../migrations/20270129000001_posts_contract_hardening.sql'));
  await run(read('../migrations/20270201000000_post_comment_profile_rpc.sql'));
  await run(read('../migrations/20270201000000_post_comment_profile_rpc.sql'));

  // Seed a public post owned by Alice with one image.
  await as(alice);
  await run(`
    insert into public.posts(id, user_id, caption, visibility, media)
    values ('${postA}', '${alice}', 'Sunset', 'everyone',
            '[{"path":"${alice}/sunset.jpg"}]'::jsonb);
  `);

  // 1. Public post visible to Bob with server-authoritative follow state.
  await as(bob);
  let feed = await rows(`select * from public.get_posts_feed('${bob}', 20)`);
  assert.equal(feed.length, 1);
  assert.equal(feed[0].is_following, false);
  assert.deepEqual(feed[0].reaction_breakdown, {});

  // A caller cannot borrow another user's viewer identity. The public post is
  // still visible with Bob's own id, but Alice's viewer state is never returned.
  const spoofedFeed = await rows(
    `select * from public.get_posts_feed('${alice}', 20)`,
  );
  assert.equal(spoofedFeed.length, 0);
  const ownFeed = await rows(
    `select * from public.get_posts_feed('${bob}', 20)`,
  );
  assert.equal(ownFeed.length, 1);
  const helperSpoof = await rows(`
    select public.posts_visible_to(p, '${alice}') as allowed
    from public.posts p where p.id = '${postA}'
  `);
  assert.equal(helperSpoof[0].allowed, false);
  const helperOwn = await rows(`
    select public.posts_visible_to(p, '${bob}') as allowed
    from public.posts p where p.id = '${postA}'
  `);
  assert.equal(helperOwn[0].allowed, true);

  // 2. Follow -> is_following true, 'following' mode returns the post.
  await run(`insert into public.user_follows values ('${bob}', '${alice}')`);
  feed = await rows(`select * from public.get_posts_feed('${bob}', 20, null, null, 'following')`);
  assert.equal(feed.length, 1);
  assert.equal(feed[0].is_following, true);

  // 3. Private 'only_me' post is invisible to Bob even via get_post.
  await as(alice);
  const privateId = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
  await run(`
    insert into public.posts(id, user_id, caption, visibility, media)
    values ('${privateId}', '${alice}', 'Secret', 'only_me',
            '[{"path":"${alice}/secret.jpg"}]'::jsonb);
  `);
  await as(bob);
  const priv = await rows(`select * from public.get_post('${privateId}', '${bob}')`);
  assert.equal(priv.length, 0, 'private post must not be readable');

  // 4. Hide-for-me removes feed/detail/comments visibility for the hider only.
  await run(`insert into public.post_hides(user_id, post_id) values ('${bob}', '${postA}')`);
  assert.equal((await rows(`select * from public.get_post('${postA}', '${bob}')`)).length, 0);
  assert.equal((await rows(`select * from public.get_posts_feed('${bob}', 20)`)).length, 0);
  await as(alice);
  assert.equal((await rows(`select * from public.get_post('${postA}', '${alice}')`)).length, 1);

  // 5. Blocking is bidirectional in posts_visible_to.
  await as(bob);
  await run(`delete from public.post_hides where post_id = '${postA}'`);
  await run(`insert into public.blocked_users values ('${bob}', '${alice}')`);
  assert.equal((await rows(`select * from public.get_posts_feed('${bob}', 20)`)).length, 0);
  assert.equal((await rows(`select * from public.get_post('${postA}', '${bob}')`)).length, 0);
  await run(`delete from public.blocked_users`);

  // 6. Reactions: one per user, breakdown + owner notification.
  await as(bob);
  await run(`select public.set_post_reaction('${postA}', '🔥')`);
  await run(`select public.set_post_reaction('${postA}', '❤️')`);
  const detail = await rows(`select * from public.get_post('${postA}', '${bob}')`);
  assert.equal(Number(detail[0].reaction_count), 1);
  assert.equal(detail[0].my_reaction, '❤️');
  assert.deepEqual(detail[0].reaction_breakdown, { '❤️': 1 });
  const notifs = await rows(`select * from public.bro_notification_events where kind = 'post_reaction'`);
  assert.equal(notifs.length, 1);
  assert.equal(notifs[0].user_id, alice);

  // 7. Comments, replies, editing guard, reaction + notification.
  await run(`
    insert into public.post_comments(id, post_id, user_id, content)
    values ('${commentA}', '${postA}', '${bob}', 'First');
  `);
  await as(alice);
  await run(`
    insert into public.post_comments(id, post_id, user_id, parent_id, content)
    values ('${replyA}', '${postA}', '${alice}', '${commentA}', 'Reply');
  `);
  await as(bob);
  await run(`update public.post_comments set content = 'First edited' where id = '${commentA}'`);
  const edited = await rows(`select content, updated_at from public.post_comments where id = '${commentA}'`);
  assert.equal(edited[0].content, 'First edited');
  await assert.rejects(
    () => run(`update public.post_comments set post_id = '${privateId}' where id = '${commentA}'`),
    /comment identity cannot be changed/,
  );

  await as(bob);
  await run(`select public.set_post_comment_reaction('${commentA}', '👏')`);
  const comments = await rows(`select * from public.get_post_comments('${postA}', '${bob}', 30)`);
  assert.equal(comments.length, 2);
  assert.equal(comments[0].content, 'First edited');
  assert.equal(Number(comments[0].reaction_count), 1);
  assert.equal(comments[0].my_reaction, '👏');
  assert.equal(comments[1].reply_to_content, 'First edited');
  assert.equal(comments[1].reply_to_username, 'bob');
  const commentHelperSpoof = await rows(`
    select public.post_comment_visible_to(cr, '${alice}') as allowed
    from public.post_comment_reactions cr
    where cr.comment_id = '${commentA}' and cr.user_id = '${bob}'
  `);
  assert.equal(commentHelperSpoof[0].allowed, false);
  const commentNotifs = await rows(`select * from public.bro_notification_events where kind = 'post_comment'`);
  assert.equal(commentNotifs.length, 1);
  assert.equal(commentNotifs[0].user_id, alice);
  // The reply was written as Alice to Bob's comment: Bob gets a post_reply event.
  const replyNotifs = await rows(`select * from public.bro_notification_events where kind = 'post_reply'`);
  assert.equal(replyNotifs.length, 1);
  assert.equal(replyNotifs[0].user_id, bob);

  // Keyset cursor: requesting comments before the first returns the second.
  const cursorTs = comments[0].created_at instanceof Date
    ? comments[0].created_at.toISOString()
    : String(comments[0].created_at);
  const next = await rows(
    `select * from public.get_post_comments('${postA}', '${bob}', 30, '${cursorTs}', '${comments[0].id}')`
  );
  assert.equal(next.length, 1);
  assert.equal(next[0].id, replyA);

  // Every viewer-bound read rejects a mismatched p_viewer, while the normal
  // client signature continues to work.
  assert.equal(
    (await rows(`select * from public.get_post('${postA}', '${alice}')`)).length,
    0,
  );
  assert.equal(
    (await rows(`select * from public.get_post('${postA}', '${bob}')`)).length,
    1,
  );
  assert.equal(
    (await rows(`select * from public.get_post_comments('${postA}', '${alice}', 30)`)).length,
    0,
  );
  assert.equal(
    (await rows(`select * from public.get_post_comments('${postA}', '${bob}', 30)`)).length,
    2,
  );
  assert.equal(
    (await rows(`select * from public.get_trending_posts('${alice}', 6)`)).length,
    0,
  );
  assert.equal(
    (await rows(`select * from public.get_trending_posts('${bob}', 6)`)).length,
    1,
  );

  // Profile enrichment is explicit, not a PostgREST relationship embed. The
  // single-comment and reaction RPCs return the same author data as the list.
  const singleComment = await rows(
    `select * from public.get_post_comment('${commentA}', '${bob}')`,
  );
  assert.equal(singleComment.length, 1);
  assert.equal(singleComment[0].author_username, 'bob');
  assert.equal(singleComment[0].author_avatar_config.enabled, true);
  assert.equal(singleComment[0].author_avatar_config.preset, 'cat');
  assert.equal(singleComment[0].my_reaction, '👏');
  assert.equal(
    (await rows(
      `select * from public.get_post_comment('${commentA}', '${alice}')`,
    )).length,
    0,
    'a viewer cannot borrow another user identity',
  );
  const reactionRows = await rows(
    `select * from public.get_post_reactions('${postA}', '${bob}')`,
  );
  assert.equal(reactionRows.length, 1);
  assert.equal(reactionRows[0].username, 'bob');
  assert.equal(reactionRows[0].avatar_config.enabled, true);
  assert.equal(reactionRows[0].emoji, '❤️');

  // A lost response followed by a retry returns the original row. The operation
  // id is scoped to the exact content/parent operation and cannot be reused for
  // a different comment.
  const operationId = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee';
  const firstRetry = await rows(`
    select * from public.add_post_comment(
      '${postA}', 'Retry safe', null, '${operationId}'
    )
  `);
  const secondRetry = await rows(`
    select * from public.add_post_comment(
      '${postA}', 'Retry safe', null, '${operationId}'
    )
  `);
  assert.equal(firstRetry[0].id, secondRetry[0].id);
  assert.equal(
    (await rows(
      `select id from public.post_comments where id = '${operationId}'`,
    )).length,
    1,
  );
  await assert.rejects(
    () => run(`
      select public.add_post_comment(
        '${postA}', 'Different content', null, '${operationId}'
      )
    `),
    /operation id was already used/,
  );

  // Merge-duplicates save upsert is supported by the new UPDATE policy.
  await run(`
    insert into public.post_saves(post_id, user_id) values ('${postA}', '${bob}')
    on conflict (post_id, user_id) do update
      set post_id = excluded.post_id, user_id = excluded.user_id;
  `);
  assert.equal(
    (await rows(`select * from public.get_saved_posts('${bob}', 20)`)).length,
    1,
  );
  assert.equal(
    (await rows(`select * from public.get_saved_posts('${alice}', 20)`)).length,
    0,
  );

  // PUBLIC's default function execute grant and anonymous table grants are not
  // left behind as a bypass around the authenticated RLS policies.
  await run(`reset role; set role anon; select set_config('request.jwt.claim.sub','',false);`);
  await assert.rejects(
    () => rows(`select * from public.get_posts_feed('${alice}', 20)`),
    /permission denied/,
  );
  await assert.rejects(
    () => rows(`select * from public.posts`),
    /permission denied/,
  );

  console.log('bro_posts_upgrade: all migration & RLS assertions passed');
} finally {
  await db.close();
}
