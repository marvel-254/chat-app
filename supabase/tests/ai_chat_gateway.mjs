import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const read = (path) => readFileSync(new URL(path, import.meta.url), 'utf8');
const run = (sql) => db.exec(sql);
const rows = async (sql) => (await db.query(sql)).rows;
const id = (n) => `10000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const operator = id(1), otherUser = id(2);
const savedConversation = id(10), sharedConversation = id(11);
const assume = (role, uid = '', claims = {}) => run(`
  reset role;
  set role ${role};
  select set_config('request.jwt.claim.sub','${uid}',false);
  select set_config('request.jwt.claims','${JSON.stringify({ sub: uid, role, ...claims })}',false);
`);

try {
  await run(read('./bro_fixture.sql'));
  await run(`
    alter table vault.decrypted_secrets add column id uuid;
    update vault.decrypted_secrets set id = gen_random_uuid();
    alter table vault.decrypted_secrets alter column id set not null;
    create unique index decrypted_secrets_id on vault.decrypted_secrets(id);
    create function auth.jwt() returns jsonb language sql stable as $$
      select nullif(current_setting('request.jwt.claims',true),'')::jsonb
    $$;
    grant execute on function auth.jwt() to anon,authenticated,service_role;
    create function vault.create_secret(p_secret text,p_name text,p_description text)
      returns uuid language plpgsql security definer as $$
      declare v_id uuid := gen_random_uuid();
      begin
        insert into vault.decrypted_secrets(id,name,decrypted_secret)
          values(v_id,p_name,p_secret);
        return v_id;
      end;
    $$;
    create function vault.update_secret(p_id uuid,p_secret text,p_name text,p_description text)
      returns uuid language plpgsql security definer as $$
      begin
        update vault.decrypted_secrets
          set name=p_name,decrypted_secret=p_secret where id=p_id;
        if not found then raise exception 'missing fixture secret'; end if;
        return p_id;
      end;
    $$;
    insert into auth.users values ('${operator}'),('${otherUser}');
  `);
  await run(read('../migrations/20261129190000_ai_admin.sql'));
  await run(read('../migrations/20261129210000_ai_chat_gateway.sql'));
  await run(`insert into private.ai_operator_allowlist(user_id) values ('${operator}');`);

  await assume('authenticated', operator, { aal: 'aal1' });
  assert.equal((await rows('select public.is_ai_operator(false) ok'))[0].ok, true);
  assert.equal((await rows('select public.is_ai_operator(true) ok'))[0].ok, false);
  await assert.rejects(
    rows("select public.ai_admin_rotate_key('fixture-provider-key-first-value')"),
    /Operator MFA required|42501/i,
  );

  await assume('authenticated', operator, { aal: 'aal2' });
  const firstRotation = (await rows(
    "select public.ai_admin_rotate_key('fixture-provider-key-first-value') result",
  ))[0].result;
  assert.equal(firstRotation.version, 1);
  assert.equal(JSON.stringify(firstRotation).includes('fixture-provider-key-first-value'), false);

  const secondRotation = (await rows(
    "select public.ai_admin_rotate_key('fixture-provider-key-second-value') result",
  ))[0].result;
  assert.equal(secondRotation.version, 2);
  assert.equal(JSON.stringify(secondRotation).includes('fixture-provider-key-second-value'), false);
  await assert.rejects(rows('select public.ai_chat_provider_key()'), /permission denied/i);

  await assume('service_role', '', { role: 'service_role' });
  assert.equal(
    (await rows('select public.ai_chat_provider_key() value'))[0].value,
    'fixture-provider-key-second-value',
  );

  const rateClaims = await Promise.all(Array.from({ length: 11 }, (_, index) =>
    rows(`select public.ai_chat_reserve_turn(
      '${operator}','${id(100 + index)}',false
    ) result`)
  ));
  assert.equal(rateClaims.filter((result) => result[0].result.allowed).length, 10);
  assert.equal(
    rateClaims.filter((result) => result[0].result.reason === 'rate_limit').length,
    1,
  );

  await assume('postgres');
  await run(`
    delete from private.ai_chat_reservations;
    delete from private.ai_chat_rate_events;
    delete from private.ai_chat_conversation_usage;
    update private.ai_chat_policy set max_requests_per_window=1000 where singleton=true;
  `);
  await assume('service_role', '', { role: 'service_role' });
  for (let index = 0; index < 20; index++) {
    const result = (await rows(`select public.ai_chat_reserve_turn(
      '${operator}','${savedConversation}',false
    ) result`))[0].result;
    assert.equal(result.allowed, true);
  }
  const chatCapped = (await rows(`select public.ai_chat_reserve_turn(
    '${operator}','${savedConversation}',false
  ) result`))[0].result;
  assert.equal(chatCapped.allowed, false);
  assert.equal(chatCapped.reason, 'conversation_limit');

  await assume('postgres');
  await run(`
    delete from private.ai_chat_reservations;
    delete from private.ai_chat_rate_events;
    delete from private.ai_chat_conversation_usage;
    update private.ai_chat_policy set max_requests_per_window=1000 where singleton=true;
  `);
  await assume('service_role', '', { role: 'service_role' });
  for (let index = 0; index < 100; index++) {
    const result = (await rows(`select public.ai_chat_reserve_turn(
      '${operator}','${id(1000 + index)}',false
    ) result`))[0].result;
    assert.equal(result.allowed, true);
  }
  const dailyCapped = (await rows(`select public.ai_chat_reserve_turn(
    '${operator}','${id(1200)}',false
  ) result`))[0].result;
  assert.equal(dailyCapped.allowed, false);
  assert.equal(dailyCapped.reason, 'daily_limit');

  await assume('postgres');
  await run(`
    delete from private.ai_chat_reservations;
    delete from private.ai_chat_rate_events;
    delete from private.ai_chat_conversation_usage;
  `);
  await assume('service_role', '', { role: 'service_role' });
  const savedReservation = (await rows(`select public.ai_chat_reserve_turn(
    '${operator}','${savedConversation}',true
  ) result`))[0].result;
  await run(`select public.ai_chat_persist_turn(
    '${operator}',
    '${savedConversation}',
    '${savedReservation.reservationId}',
    '[{"role":"user","content":"private saved prompt"},{"role":"assistant","content":"private saved reply"}]'::jsonb,
    'private saved prompt'
  );`);
  await run(`select public.ai_chat_settle_turn('${savedReservation.reservationId}',true);`);

  const wrongOwner = (await rows(`select public.ai_chat_reserve_turn(
    '${otherUser}','${savedConversation}',true
  ) result`))[0].result;
  assert.equal(wrongOwner.allowed, false);
  assert.equal(wrongOwner.reason, 'conversation_unavailable');

  await assume('authenticated', otherUser, { aal: 'aal2' });
  assert.equal((await rows('select count(*)::int count from public.ai_conversations'))[0].count, 0);
  assert.equal((await rows('select count(*)::int count from public.ai_chat_messages'))[0].count, 0);
  await run(`delete from public.ai_conversations where id='${savedConversation}';`);

  await assume('authenticated', operator, { aal: 'aal2' });
  assert.equal((await rows('select count(*)::int count from public.ai_conversations'))[0].count, 1);
  assert.equal((await rows('select count(*)::int count from public.ai_chat_messages'))[0].count, 2);
  const status = (await rows('select public.ai_admin_status() result'))[0].result;
  assert.equal(status.provider.activeVersion, 2);
  assert.equal(status.metrics.periodDays, 7);
  assert.equal(JSON.stringify(status).includes('fixture-provider-key'), false);
  assert.equal(JSON.stringify(status).includes('private saved prompt'), false);

  await run(`delete from public.ai_conversations where id='${savedConversation}';`);
  assert.equal((await rows('select count(*)::int count from public.ai_chat_messages'))[0].count, 0);
  console.log('AI key protection, quota caps, saved-chat ownership and aggregate status passed.');
} catch (error) {
  console.error(error.stack ?? error, error.code ?? '', error.detail ?? '');
  process.exitCode = 1;
} finally {
  await db.close();
}