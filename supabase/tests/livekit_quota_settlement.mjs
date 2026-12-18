import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const run = (sql) => db.exec(sql);
const rows = async (sql) => (await db.query(sql)).rows;
const id = (n) => `10000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const a = id(1), b = id(2), c = id(3), dm = id(4);
const call = (n) => id(100 + n);
let currentRole = 'postgres';
let currentUid = '';
const assume = async (role, uid = '') => {
  currentRole = role;
  currentUid = uid;
  await run(`reset role; set role ${role}; select set_config('request.jwt.claim.sub','${uid}',false);`);
};
const asService = async (fn) => {
  const role = currentRole, uid = currentUid;
  await assume('service_role');
  try { return await fn(); } finally { await assume(role, uid); }
};
const start = (n) => rows(`select * from start_bro_call('${call(n)}','${dm}','${b}',false)`);
const advance = (n, action) => rows(`select * from advance_bro_call('${call(n)}','${action}')`);
const reserve = async (n, minutes = 30) => (await rows(`select reserve_livekit_call('${call(n)}', ${minutes}) as result`))[0].result;
const usage = () => asService(async () =>
  (await rows("select connection_minutes from livekit_usage where month = date_trunc('month', now())::date"))[0]?.connection_minutes ?? 0);
const reservation = (n) => asService(async () =>
  (await rows(`select * from livekit_call_reservations where call_id='${call(n)}'`))[0]);

try {
  await run(read('./bro_fixture.sql'));
  await run(read('../migrations/20261120120000_call_sessions.sql'));
  await run(read('../migrations/20261216_livekit_quota.sql'));
  await run(read('../migrations/20261225000000_livekit_quota_settlement.sql'));
  await run(`insert into auth.users values ('${a}'),('${b}'),('${c}');
    insert into conversations values ('${dm}');
    insert into conversation_participants values ('${dm}','${a}'),('${dm}','${b}');`);

  await assume('authenticated', a);
  await start(1);

  // Clients can no longer invoke quota mutation or settlement RPCs.
  await assume('authenticated', a);
  await assert.rejects(rows(`select reserve_livekit_call('${call(1)}', 30)`), /permission denied/);
  await assert.rejects(rows("select check_livekit_quota(30)"), /permission denied/);
  await assert.rejects(rows("select release_livekit_quota(30)"), /permission denied/);
  await assert.rejects(run('select * from livekit_call_reservations'), /permission denied/);

  // Only the service role can reserve, and a second token for the same call is free.
  await assume('service_role');
  assert.equal(await reserve(1), 'reserved');
  assert.equal(await reserve(1), 'existing');
  assert.equal(await usage(), 30);
  assert.equal((await reservation(1)).reserved_minutes, 30);

  // A 90-second connected call settles to 2 rounded-up minutes and releases 28.
  await assume('authenticated', b);
  assert.equal((await advance(1, 'accept'))[0].status, 'accepted');
  await assume('authenticated', a);
  assert.equal((await advance(1, 'connected'))[0].status, 'connected');
  await assume('postgres');
  await run(`update call_sessions set connected_at = now() - interval '90 seconds' where id='${call(1)}'`);
  await run(`update call_sessions set expires_at = now() + interval '1 minute' where id='${call(1)}'`);
  await assume('authenticated', a);
  assert.equal((await advance(1, 'end'))[0].status, 'completed');
  assert.equal(await usage(), 2);
  const settled = await reservation(1);
  assert.equal(settled.settled_minutes, 2);
  assert.ok(settled.settled_at);

  // A call that never connects releases the entire reservation.
  await assume('authenticated', a);
  await start(2);
  await assume('service_role');
  assert.equal(await reserve(2), 'reserved');
  assert.equal(await usage(), 32);
  await assume('authenticated', a);
  assert.equal((await advance(2, 'end'))[0].status, 'cancelled');
  assert.equal(await usage(), 2);
  assert.equal((await reservation(2)).settled_minutes, 0);

  // Expiry/cron terminal updates settle too; cron updates ended_at directly.
  await assume('authenticated', a);
  await start(3);
  await assume('service_role');
  assert.equal(await reserve(3), 'reserved');
  assert.equal(await usage(), 32);
  await assume('postgres');
  await run(`update call_sessions set expires_at=now() - interval '1 second' where id='${call(3)}'`);
  await run(`update call_sessions set status='missed', ended_at=expires_at
    where id='${call(3)}' and ended_at is null and expires_at <= now()`);
  assert.equal(await usage(), 2);
  assert.equal((await reservation(3)).settled_minutes, 0);

  // Settling twice is idempotent.
  await assume('service_role');
  await run(`select settle_livekit_call('${call(3)}')`);
  assert.equal(await usage(), 2);

  // Exhausted monthly allowance rejects new reservations without charging.
  await assume('postgres');
  await run(`update livekit_usage set connection_minutes=4990 where month=date_trunc('month', now())::date`);
  await assume('authenticated', a);
  await start(4);
  await assume('service_role');
  assert.equal(await reserve(4), 'quota_exhausted');
  assert.equal(await usage(), 4990);
  assert.equal(await reservation(4), undefined);

  // Terminal calls cannot obtain a reservation.
  await assume('authenticated', a);
  assert.equal((await advance(4, 'end'))[0].status, 'cancelled');
  await start(5);
  await assert.rejects(advance(5, 'accept'), /no longer ringing/);
  await assume('authenticated', b);
  await advance(5, 'reject');
  await assume('service_role');
  assert.equal(await reserve(5), 'unavailable');

  // Attempting to exceed the per-call estimate bound is rejected.
  await assume('postgres');
  await run('update livekit_usage set connection_minutes=0 where month=date_trunc(\'month\', now())::date');
  await assert.rejects(rows(`select reserve_livekit_call('${call(1)}', 121)`), /Invalid LiveKit reservation/);
  await assert.rejects(rows(`select reserve_livekit_call('${call(1)}', -1)`), /Invalid LiveKit reservation/);

  console.log('LiveKit reservation authorization, quota locking/bounds, actual-duration settlement and release passed.');
} catch (error) {
  console.error(error.message, error.code ?? '', error.detail ?? '', error.where ?? '', error.query?.slice(0, 100));
  process.exitCode = 1;
} finally {
  await db.close();
}
