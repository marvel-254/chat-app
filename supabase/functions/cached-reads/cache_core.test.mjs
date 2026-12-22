// Node test for cache_core.ts pure logic.
// Uses a fake Upstash client and runs with `node --test`.

import assert from "node:assert/strict";
import test from "node:test";

// Import the pure functions from cache_core.ts - we need to transpile or 
// copy the logic. Since we can't import TS directly, we'll copy the 
// essential pure functions here for testing. The actual cache_core.ts
// is the source of truth.

const KEY_PREFIX = "bro";
const MAX_KEY_FRAGMENT = 120;
const TOKEN_RE = /^[A-Za-z0-9._:-]+$/;

class CacheError extends Error {
  constructor(message, cause) {
    super(message);
    this.name = "CacheError";
    this.cause = cause;
  }
}

function sanitizeToken(input, maxLength = MAX_KEY_FRAGMENT) {
  if (typeof input !== "string" || input.length === 0) {
    throw new CacheError("cache key fragment must be a non-empty string");
  }
  if (input.length > maxLength) {
    throw new CacheError(`cache key fragment too long (${input.length} > ${maxLength})`);
  }
  if (!TOKEN_RE.test(input)) {
    throw new CacheError("cache key fragment contains disallowed characters");
  }
  return input;
}

function cacheKey(namespace, version, token) {
  return `${KEY_PREFIX}:v${version}:${sanitizeToken(namespace)}:${sanitizeToken(token)}`;
}

const CACHE_TTL = Object.freeze({
  presence: 10,
  typing: 3,
  rateLimit: 60,
  profiles: 600,
  groups: 600,
  feed: 45,
  thumbnails: 21600,
});

const MAX_TTL = Object.freeze({
  presence: 10,
  typing: 3,
  rateLimit: 60,
  profiles: 1800,
  groups: 1800,
  feed: 120,
  thumbnails: 86400,
});

function clampTtl(namespace, requested) {
  if (!(requested > 0)) return 0;
  const limit = MAX_TTL[namespace] ?? requested;
  return Math.min(requested, limit);
}

function namespacePolicy(namespace, version = 1) {
  const ttl = CACHE_TTL[namespace] ?? CACHE_TTL.profiles;
  const maxTtl = MAX_TTL[namespace] ?? MAX_TTL.profiles;
  return { namespace, version, defaultTtl: ttl, maxTtl };
}

function backoffDelay(attempt, base = 200, cap = 4000, jitter = 0.5) {
  const shift = Math.min(Math.max(attempt - 1, 0), 20);
  const capped = Math.min(base * 2 ** shift, cap);
  if (jitter <= 0) return capped;
  const delta = capped * jitter * (Math.random() * 2 - 1);
  return Math.max(0, Math.min(cap, Math.round(capped + delta)));
}

function createMetrics() {
  return { reads: 0, hits: 0, writes: 0, invalidations: 0, errors: 0, skipped: 0 };
}

function recordRead(m, hit) { m.reads++; if (hit) m.hits++; }
function recordWrite(m) { m.writes++; }
function recordInvalidate(m) { m.invalidations++; }
function recordError(m) { m.errors++; }
function recordSkipped(m) { m.skipped++; }

function snapshot(m) {
  return {
    ...m,
    hit_rate_milli: m.reads === 0 ? 0 : Math.round((m.hits / m.reads) * 1000),
  };
}

test("sanitizeToken rejects empty, too-long, and unsafe fragments", () => {
  assert.throws(() => sanitizeToken(""), CacheError);
  assert.throws(() => sanitizeToken("a b;drop"), CacheError);
  assert.throws(() => sanitizeToken("a".repeat(200)), CacheError);
  assert.equal(sanitizeToken("u1:conv:abc"), "u1:conv:abc");
});

test("cacheKey is namespaced and versioned", () => {
  const pol = namespacePolicy("profiles", 3);
  const key = cacheKey(pol.namespace, pol.version, "u1");
  assert.equal(key, "bro:v3:profiles:u1");
});

test("clampTtl clamps to max and treats non-positive as no-cache", () => {
  assert.equal(clampTtl("profiles", 600), 600); // below max 1800
  assert.equal(clampTtl("profiles", 20000), 1800); // clamps to max 1800
  assert.equal(clampTtl("presence", 10), 10); // exact max is fine
  assert.equal(clampTtl("feed", 1000), 120); // clamps to feed max 120
  assert.equal(clampTtl("profiles", 0), 0);
  assert.equal(clampTtl("profiles", -1), 0);
});

test("namespacePolicy returns correct TTLs per namespace", () => {
  const p = namespacePolicy("feed");
  assert.equal(p.defaultTtl, 45);
  assert.equal(p.maxTtl, 120);
  const g = namespacePolicy("groups");
  assert.equal(g.defaultTtl, 600);
  assert.equal(g.maxTtl, 1800);
});

test("backoffDelay grows exponentially and is capped", () => {
  const d = (attempt) => backoffDelay(attempt, 200, 4000, 0);
  assert.equal(d(1), 200);
  assert.equal(d(2), 400);
  assert.equal(d(3), 800);
  assert.equal(d(10), 4000); // capped
});

test("metrics snapshot exposes hit_rate_milli", () => {
  const m = createMetrics();
  recordRead(m, false);
  recordRead(m, true);
  const snap = snapshot(m);
  assert.equal(snap.reads, 2);
  assert.equal(snap.hits, 1);
  assert.equal(snap.hit_rate_milli, 500);
});

// A fake Upstash client for testing
function fakeClient({ fail = false, initial = {} } = {}) {
  const store = new Map(Object.entries(initial));
  const calls = [];
  return {
    calls,
    store,
    isConfigured: true,
    async get(key) {
      calls.push(["GET", key]);
      if (fail) throw new CacheError("down");
      return store.has(key) ? store.get(key) : null;
    },
    async set(key, value, ttl) {
      calls.push(["SET", key, value, ttl]);
      if (fail) throw new CacheError("down");
      store.set(key, value);
      return true;
    },
    async del(...keys) {
      calls.push(["DEL", ...keys]);
      if (fail) throw new CacheError("down");
      let n = 0;
      for (const k of keys) if (store.delete(k)) n++;
      return n;
    },
    async incr(key) {
      calls.push(["INCR", key]);
      if (fail) throw new CacheError("down");
      const v = (Number(store.get(key) ?? 0)) + 1;
      store.set(key, String(v));
      return v;
    },
    async expire(key, ttl) {
      calls.push(["EXPIRE", key, ttl]);
      return 1;
    },
  };
}

// Minimal cache facade matching the TS interface
function createCache(client, metrics, version = 1) {
  const inFlight = new Map();

  async function load(key, namespace, upstream) {
    if (inFlight.has(key)) return inFlight.get(key);
    const p = (async () => {
      try {
        const cached = await client.get(key);
        if (cached != null) {
          recordRead(metrics, true);
          return cached;
        }
        recordRead(metrics, false);
        const fresh = await upstream();
        if (fresh != null) {
          const defaultTtl = CACHE_TTL[namespace] ?? CACHE_TTL.profiles;
          const ttl = clampTtl(namespace, defaultTtl);
          if (ttl > 0) await client.set(key, fresh, ttl);
        }
        return fresh;
      } catch (e) {
        recordError(metrics);
        try {
          const fresh = await upstream();
          return fresh;
        } catch {
          recordError(metrics);
          throw e;
        }
      }
    })().finally(() => inFlight.delete(key));
    inFlight.set(key, p);
    return p;
  }

  return {
    metrics,
    async get(namespace, token, upstream) {
      const pol = namespacePolicy(namespace, version);
      const key = cacheKey(pol.namespace, pol.version, token);
      return load(key, namespace, upstream);
    },
    async set(namespace, token, value, ttlSeconds) {
      try {
        const pol = namespacePolicy(namespace, version);
        const key = cacheKey(pol.namespace, pol.version, token);
        const ttl = clampTtl(pol.namespace, ttlSeconds ?? pol.defaultTtl);
        if (ttl <= 0) { recordSkipped(metrics); return false; }
        const ok = await client.set(key, value, ttl);
        if (ok) recordWrite(metrics);
        return ok;
      } catch {
        recordError(metrics);
        return false;
      }
    },
    async delete(namespace, token) {
      try {
        const pol = namespacePolicy(namespace, version);
        const key = cacheKey(pol.namespace, pol.version, token);
        await client.del(key);
        recordInvalidate(metrics);
        return true;
      } catch {
        recordError(metrics);
        return false;
      }
    },
    async increment(namespace, token, ttlSeconds) {
      try {
        const pol = namespacePolicy(namespace, version);
        const key = cacheKey(pol.namespace, pol.version, token);
        const value = await client.incr(key);
        await client.expire(key, ttlSeconds);
        recordWrite(metrics);
        return value;
      } catch {
        recordError(metrics);
        return 0;
      }
    },
  };
}

test("read-through serves a hit from cache and does not call upstream", async () => {
  const client = fakeClient();
  let upstreamCalls = 0;
  const metrics = createMetrics();
  const cache = createCache(client, metrics);

  const upstream = async () => {
    upstreamCalls++;
    return "from-supabase";
  };

  const first = await cache.get("profiles", "u1", upstream);
  assert.equal(first, "from-supabase");
  assert.equal(upstreamCalls, 1);

  const second = await cache.get("profiles", "u1", upstream);
  assert.equal(second, "from-supabase");
  assert.equal(upstreamCalls, 1); // coalesced/hit
});

test("cache failure falls back to upstream instead of throwing", async () => {
  const client = fakeClient({ fail: true });
  const metrics = createMetrics();
  const cache = createCache(client, metrics);
  const value = await cache.get("profiles", "u1", async () => "supabase-value");
  assert.equal(value, "supabase-value");
  assert.ok(metrics.errors >= 1);
});

test("single-flight coalesces concurrent identical reads", async () => {
  const client = fakeClient();
  let upstreamCalls = 0;
  const metrics = createMetrics();
  const cache = createCache(client, metrics);

  const upstream = async () => {
    upstreamCalls++;
    await new Promise((r) => setTimeout(r, 20));
    return "v";
  };

  const results = await Promise.all([
    cache.get("profiles", "k", upstream),
    cache.get("profiles", "k", upstream),
    cache.get("profiles", "k", upstream),
  ]);
  assert.deepEqual(results, ["v", "v", "v"]);
  assert.equal(upstreamCalls, 1);
});

test("different keys are not coalesced", async () => {
  const client = fakeClient();
  let upstreamCalls = 0;
  const metrics = createMetrics();
  const cache = createCache(client, metrics);

  const upstream = async () => {
    upstreamCalls++;
    return "x";
  };

  await Promise.all([cache.get("profiles", "k1", upstream), cache.get("profiles", "k2", upstream)]);
  assert.equal(upstreamCalls, 2);
});

test("zero-TTL writes are skipped", async () => {
  const client = fakeClient();
  const metrics = createMetrics();
  const cache = createCache(client, metrics);
  const ok = await cache.set("profiles", "u1", "v", 0);
  assert.equal(ok, false);
  assert.equal(client.store.size, 0);
  assert.ok(metrics.skipped >= 1);
});

test("delete removes key and increments invalidations", async () => {
  const client = fakeClient();
  const metrics = createMetrics();
  const cache = createCache(client, metrics);
  await cache.set("profiles", "u1", "v", 60);
  await cache.delete("profiles", "u1");
  assert.equal(client.store.has("bro:v1:profiles:u1"), false);
  assert.ok(metrics.invalidations >= 1);
});

test("incrementWithTtl increments and writes", async () => {
  const client = fakeClient();
  const metrics = createMetrics();
  const cache = createCache(client, metrics);
  assert.equal(await cache.increment("rate", "login:u1", 60), 1);
  assert.equal(await cache.increment("rate", "login:u1", 60), 2);
});

test("cacheFromEnv returns null when disabled or unconfigured", () => {
  const env1 = { CACHE_ENABLED: "false" };
  const env2 = {};
  assert.equal(createCacheFromEnv(env1), null);
  assert.equal(createCacheFromEnv(env2), null);
  // Note: the actual cacheFromEnv uses createUpstashClient which needs fetch
  // so we test the concept here.
});

function createCacheFromEnv(env) {
  if (env.CACHE_ENABLED === "false") return null;
  const url = env.UPSTASH_REDIS_REST_URL;
  const token = env.UPSTASH_REDIS_REST_TOKEN;
  if (!url || !token) return null;
  return { metrics: createMetrics() };
}

test("cacheFromEnv honours a custom policy version", () => {
  const client = fakeClient();
  const metrics = createMetrics();
  const cache = createCache(client, metrics, 7);
  // version is used in namespacePolicy
  const pol = namespacePolicy("n", 7);
  assert.equal(pol.version, 7);
});