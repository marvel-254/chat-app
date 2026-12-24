import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const run = (sql) => db.exec(sql);
const rows = async (sql) => (await db.query(sql)).rows;
const as = (role) => run(`reset role; set role ${role};`);
const email = 'victim@example.com';

try {
  await run('create role anon; create role authenticated;');
  await run(read('../migrations/20261217_auth_guard.sql'));
  await run(read('../migrations/20261218_fix_auth_guard.sql'));
  await run(read('../migrations/20261220_fix_auth_guard_v2.sql'));

  await as('anon');
  for (let attempt = 0; attempt < 5; attempt++) {
    await rows(`select public.auth_guard_fail('${email}')`);
  }
  const beforeFix = (await rows(
    `select public.auth_guard_check('${email}') as result`
  ))[0].result;
  assert.equal(beforeFix.allowed, false, 'reproduces public email lockout');

  await as('postgres');
  await run(read('../migrations/20270103000001_auth_guard_remediation.sql'));
  assert.equal(
    (await rows("select to_regclass('public.auth_guard') as relation_name"))[0]
      .relation_name,
    null
  );

  await as('anon');
  await rows(`select public.auth_guard_fail('${email}')`);
  await rows(`select public.auth_guard_reset('${email}')`);
  const afterFix = (await rows(
    `select public.auth_guard_check('${email}') as result`
  ))[0].result;
  assert.deepEqual(afterFix, { allowed: true, retry_in_seconds: 0 });

  await as('authenticated');
  await rows(`select public.auth_guard_fail('${email}')`);
  const authenticatedCheck = (await rows(
    `select public.auth_guard_check('${email}') as result`
  ))[0].result;
  assert.deepEqual(authenticatedCheck, { allowed: true, retry_in_seconds: 0 });

  console.log('Auth guard lockout reproduction and remediation passed.');
} catch (error) {
  console.error(error.stack ?? error, error.code ?? '', error.detail ?? '');
  process.exitCode = 1;
} finally {
  await db.close();
}