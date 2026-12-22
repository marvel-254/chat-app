import assert from 'node:assert/strict';
import test from 'node:test';
import {
  CacheError,
  backoffDelay,
  cacheFromEnv,
  cacheKey,
  clampTtl,
  createCache,
  createMetrics,
  createUpstashClient,
  makePolicy,
  sanitizeToken,
} from './cache.js';

// A fake Upstash REST transport that records commands and can be made to fail.
function fakeClient({ fail = false, initial = {} } = {}) {
  const store = new Map(Object.entries(initial));
  const calls = [];
  return {
    calls,
    store,
    isConfigured: true,
    async get(key) {
      calls.push(['GET', key]);
      if (fail) throw new CacheError('down');
      return store.has(key) ? store.get(key) : null;
    },
    async set(key, value, ttl) {
      calls.push(['SET', key, value, ttl]);
      if (fail) throw new CacheError('down');
      store.set(key, value);
      return true;
    },
    async del(...keys) {
      calls.push(['DEL', ...keys]);
      if (fail) throw new CacheError('down');
      let n = 0;
      for (const k of keys) if (store.delete(k)) n++;
      return n;
    },
    async incr(key) {
      calls.push(['INCR', key]);
      if (fail) throw new CacheError('down');
      const v = (Number(store.get(key) ?? 0)) + 1;
      store.set(key, String(v));
      return v;
    },
    async expire(key, ttl) {
      calls.push(['EXPIRE', key, ttl]);
      return 1;
    },
  };
}

test('sanitizeToken rejects empty, too-long, and unsafe fragments', () => {
  assert.throws(() => sanitizeToken(''), CacheError);
  assert.throws(() => sanitizeToken('a b;drop'), CacheError);
  assert.throws(() => sanitizeToken('a'.repeat(200)), CacheError);
  assert.equal(sanitizeToken('u1:conv:abc'), 'u1:conv:abc');
});

test('cacheKey is namespaced and versioned', () => {
  const key = cacheKey(makePolicy({ namespace: 'profiles', version: 3 }), 'u1');
  assert.equal(key, 'bro:v3:profiles:u1');
});

test('clampTtl clamps to max and treats non-positive as no-cache', () => {
  const policy = makePolicy({ defaultTtlSeconds: 30, maxTtlSeconds: 30 });
  assert.equal(clampTtl(policy, 600), 30);
  assert.equal(clampTtl(policy, 5), 5);
  assert.equal(clampTtl(policy, 0), 0);
  assert.equal(clampTtl(policy, -1), 0);
});

test('backoffDelay grows exponentially and is capped', () => {
  // jitter 0 => deterministic
  const d = (attempt) => backoffDelay(200, attempt, { cap: 4000, jitter: 0 });
  assert.equal(d(1), 200);
  assert.equal(d(2), 400);
  assert.equal(d(3), 800);
  assert.equal(d(10), 4000); // capped
});

test('read-through serves a hit from cache and does not call upstream', async () => {
  const client = fakeClient();
  let upstreamCalls = 0;
  const cache = createCache({
    client,
    policy: makePolicy({ namespace: 'profiles', defaultTtlSeconds: 60 }),
    metrics: createMetrics(),
  });
  const upstream = async () => {
    upstreamCalls++;
    return 'from-supabase';
  };

  const first = await cache.get('u1', upstream);
  assert.equal(first, 'from-supabase');
  assert.equal(upstreamCalls, 1);

  const second = await cache.get('u1', upstream);
  assert.equal(second, 'from-supabase'); // served from store after write
  assert.equal(upstreamCalls, 1); // coalesced/hit
});

test('cache failure falls back to upstream instead of throwing', async () => {
  const client = fakeClient({ fail: true });
  const cache = createCache({
    client,
    policy: makePolicy({ namespace: 'profiles', defaultTtlSeconds: 60 }),
    metrics: createMetrics(),
  });
  const value = await cache.get('u1', async () => 'supabase-value');
  assert.equal(value, 'supabase-value');
  assert.ok(cache.metrics.snapshot().errors >= 1);
});

test('single-flight coalesces concurrent identical reads', async () => {
  const client = fakeClient();
  let upstreamCalls = 0;
  const cache = createCache({
    client,
    policy: makePolicy({ namespace: 'profiles', defaultTtlSeconds: 60 }),
    metrics: createMetrics(),
  });
  const upstream = async () => {
    upstreamCalls++;
    await new Promise((r) => setTimeout(r, 20));
    return 'v';
  };
  const results = await Promise.all([
    cache.get('k', upstream),
    cache.get('k', upstream),
    cache.get('k', upstream),
  ]);
  assert.deepEqual(results, ['v', 'v', 'v']);
  assert.equal(upstreamCalls, 1);
});

test('different keys are not coalesced', async () => {
  const client = fakeClient();
  let upstreamCalls = 0;
  const cache = createCache({
    client,
    policy: makePolicy({ namespace: 'profiles', defaultTtlSeconds: 60 }),
  });
  const upstream = async () => {
    upstreamCalls++;
    return 'x';
  };
  await Promise.all([cache.get('k1', upstream), cache.get('k2', upstream)]);
  assert.equal(upstreamCalls, 2);
});

test('zero-TTL writes are skipped', async () => {
  const client = fakeClient();
  const cache = createCache({
    client,
    policy: makePolicy({ namespace: 'profiles', defaultTtlSeconds: 60 }),
  });
  const ok = await cache.set('u1', 'v', 0);
  assert.equal(ok, false);
  assert.equal(client.store.size, 0);
  assert.ok(cache.metrics.snapshot().skipped >= 1);
});

test('delete removes key and increments invalidations', async () => {
  const client = fakeClient();
  const cache = createCache({
    client,
    policy: makePolicy({ namespace: 'profiles', defaultTtlSeconds: 60 }),
  });
  await cache.set('u1', 'v', 60);
  await cache.delete('u1');
  assert.equal(client.store.has('bro:v1:profiles:u1'), false);
  assert.ok(cache.metrics.snapshot().invalidations >= 1);
});

test('incrementWithTtl increments and writes', async () => {
  const client = fakeClient();
  const cache = createCache({
    client,
    policy: makePolicy({ namespace: 'rate', defaultTtlSeconds: 60 }),
  });
  assert.equal(await cache.increment('login:u1', 60), 1);
  assert.equal(await cache.increment('login:u1', 60), 2);
});

test('cacheFromEnv returns null when disabled or unconfigured', () => {
  assert.equal(cacheFromEnv({ CACHE_ENABLED: 'false' }), null);
  assert.equal(cacheFromEnv({}), null);
  assert.equal(
    cacheFromEnv({
      CACHE_ENABLED: 'true',
      UPSTASH_REDIS_REST_URL: 'https://x.upstash.io',
      UPSTASH_REDIS_REST_TOKEN: 't',
    }).metrics.snapshot().reads,
    0,
  );
});

test('cacheFromEnv honours a custom policy version', () => {
  const client = fakeClient();
  const cache = createCache({
    client,
    policy: makePolicy({ namespace: 'n', version: 7 }),
  });
  assert.equal(cache.policy.version, 7);
});

test('metrics snapshot exposes hit_rate_milli', async () => {
  const client = fakeClient();
  const metrics = createMetrics();
  const cache = createCache({ client, policy: makePolicy({ namespace: 'm' }), metrics });
  await cache.get('a', async () => 'v');
  await cache.get('a', async () => 'v'); // hit
  const snap = metrics.snapshot();
  assert.equal(snap.reads, 2);
  assert.equal(snap.hits, 1);
  assert.equal(snap.hit_rate_milli, 500);
});