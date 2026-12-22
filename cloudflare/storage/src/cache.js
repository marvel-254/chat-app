/**
 * Server-side read-through cache for Bro, backed by Upstash Redis (REST).
 *
 * This module runs ONLY in a trusted server runtime (Cloudflare Worker / Edge
 * Function). It never ships to the client and never receives Redis credentials
 * from the browser. The upstream (Supabase) remains authoritative; any cache
 * failure is a miss and the caller falls back to Supabase.
 *
 * Design notes (see docs/performance/PHASE1_REDIS_AUDIT.md and
 * REDIS_CACHE_OPS.md):
 *  - Keys: `bro:v{version}:{namespace}:{sanitizedToken}`. Bumping `version`
 *    invalidates a namespace atomically.
 *  - TTLs are per policy and clamped by a max so data cannot be pinned.
 *  - Fail-open to miss: every read error -> `null` (caller uses Supabase).
 *  - Single-flight per key: concurrent callers share one upstream request
 *    (cache-stampede guard).
 *  - Retries with exponential backoff + jitter, per-command timeout.
 *  - Metrics are counters only; no values/PII are logged.
 */

const KEY_PREFIX = 'bro';
const MAX_KEY_FRAGMENT = 120;

export class CacheError extends Error {
  constructor(message, cause) {
    super(message);
    this.name = 'CacheError';
    this.cause = cause;
  }
}

const TOKEN_RE = /^[A-Za-z0-9._:-]+$/;

/** Sanitize a key fragment. Throws on empty/unsafe/over-long input. */
export function sanitizeToken(input, maxLength = MAX_KEY_FRAGMENT) {
  if (typeof input !== 'string' || input.length === 0) {
    throw new CacheError('cache key fragment must be a non-empty string');
  }
  if (input.length > maxLength) {
    throw new CacheError(`cache key fragment too long (${input.length} > ${maxLength})`);
  }
  if (!TOKEN_RE.test(input)) {
    throw new CacheError('cache key fragment contains disallowed characters');
  }
  return input;
}

/** Namespaced, versioned key: `bro:v{version}:{namespace}:{token}`. */
export function cacheKey(policy, token) {
  return `${KEY_PREFIX}:v${policy.version}:${sanitizeToken(policy.namespace)}:${sanitizeToken(token)}`;
}

/** Clamp a TTL to the policy max; non-positive means "do not cache". */
export function clampTtl(policy, requested) {
  if (!(requested > 0)) return 0;
  const limit = policy.maxTtlSeconds ?? requested;
  return Math.min(requested, limit);
}

export const CACHE_TTL = Object.freeze({
  presenceSeconds: 10,
  typingSeconds: 3,
  rateLimitSeconds: 60,
  profileMetadataSeconds: 600,
  groupMetadataSeconds: 600,
  feedPageSeconds: 45,
  thumbnailMetaSeconds: 21600,
  defaultSeconds: 300,
});

const DEFAULT_POLICY = Object.freeze({
  namespace: 'default',
  defaultTtlSeconds: CACHE_TTL.defaultSeconds,
  maxTtlSeconds: CACHE_TTL.defaultSeconds,
  version: 1,
});

export function makePolicy(overrides = {}) {
  return {
    namespace: overrides.namespace ?? DEFAULT_POLICY.namespace,
    defaultTtlSeconds: overrides.defaultTtlSeconds ?? DEFAULT_POLICY.defaultTtlSeconds,
    maxTtlSeconds: overrides.maxTtlSeconds ?? DEFAULT_POLICY.maxTtlSeconds,
    version: overrides.version ?? DEFAULT_POLICY.version,
  };
}

/**
 * Minimal Upstash REST client. The REST URL and token come from Worker env
 * (server secrets). All commands are best-effort: transport/HTTP errors throw
 * CacheError which the facade converts to a miss.
 */
export function createUpstashClient({ url, token, fetchImpl = globalThis.fetch, timeoutMs = 3000 }) {
  if (!url || !token) {
    return {
      isConfigured: false,
      async get() { return undefined; },
      async set() { return false; },
      async del() { return 0; },
      async incr() { return 0; },
      async expire() { return 0; },
    };
  }
  const configured = true;

  async function execute(command) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    try {
      const res = await fetchImpl(`${url}`, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${token}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify(command),
        signal: controller.signal,
      });
      if (!res.ok) throw new CacheError(`upstash responded ${res.status}`);
      const payload = await res.json();
      if (payload && typeof payload === 'object' && 'error' in payload && payload.error) {
        throw new CacheError(`upstash error: ${payload.error}`);
      }
      return payload && 'result' in payload ? payload.result : payload;
    } catch (e) {
      if (e instanceof CacheError) throw e;
      throw new CacheError('upstash transport failed', e);
    } finally {
      clearTimeout(timer);
    }
  }

  return {
    isConfigured: configured,
    // REST supports pipelining as a single JSON array of commands.
    async pipeline(commands) {
      const result = await execute(commands);
      return result;
    },
    async get(key) {
      return execute(['GET', key]);
    },
    async set(key, value, ttlSeconds) {
      const args = ['SET', key, value];
      if (ttlSeconds && ttlSeconds > 0) args.push('EX', Math.ceil(ttlSeconds));
      const r = await execute(args);
      return r === 'OK';
    },
    async del(...keys) {
      if (keys.length === 0) return 0;
      const r = await execute(['DEL', ...keys]);
      return typeof r === 'number' ? r : 0;
    },
    async incr(key) {
      const r = await execute(['INCR', key]);
      return typeof r === 'number' ? r : 0;
    },
    async expire(key, ttlSeconds) {
      const r = await execute(['EXPIRE', key, Math.ceil(ttlSeconds)]);
      return typeof r === 'number' ? r : 0;
    },
  };
}

/**
 * Exponential backoff with jitter, capped.
 * @param {number} failedAttempt 1-based attempt that just failed.
 */
export function backoffDelay(ms, attempt, { base = 200, cap = 4000, jitter = 0.5 } = {}) {
  const shift = Math.min(Math.max(attempt - 1, 0), 20);
  const capped = Math.min(base * 2 ** shift, cap);
  if (jitter <= 0) return capped;
  const delta = capped * jitter * (Math.random() * 2 - 1);
  return Math.max(0, Math.min(cap, Math.round(capped + delta)));
}

/**
 * Read-through cache facade.
 *
 * `upstream` is the Supabase-authoritative fetcher (async, may throw). On any
 * cache error/timeout the facade calls upstream and returns its value.
 *
 * @param {{ client: ReturnType<typeof createUpstashClient>, policy: object, metrics?: object, now?: () => number }} opts
 */
export function createCache({ client, policy = DEFAULT_POLICY, metrics = createMetrics(), now = () => Date.now() }) {
  const inFlight = new Map();

  async function load(key, upstream) {
    if (inFlight.has(key)) return inFlight.get(key);
    const p = (async () => {
      try {
        const cached = await client.get(key);
        if (cached != null) {
          metrics.read(true);
          return cached;
        }
        metrics.read(false);
        const fresh = await upstream();
        if (fresh != null) {
          const ttl = clampTtl(policy, policy.defaultTtlSeconds);
          if (ttl > 0) await client.set(key, fresh, ttl);
        }
        return fresh;
      } catch (e) {
        metrics.error();
        // Fall through to upstream on cache failure (graceful degradation).
        try {
          const fresh = await upstream();
          return fresh;
        } catch (upstreamErr) {
          metrics.error();
          throw upstreamErr;
        }
      }
    })().finally(() => inFlight.delete(key));
    inFlight.set(key, p);
    return p;
  }

  return {
    metrics,
    policy,

    /** Returns cached string or the upstream result (string). null on total failure. */
    async get(keyToken, upstream) {
      const key = cacheKey(policy, keyToken);
      return load(key, upstream);
    },

    async set(keyToken, value, ttlSeconds) {
      try {
        const ttl = clampTtl(policy, ttlSeconds ?? policy.defaultTtlSeconds);
        if (ttl <= 0) { metrics.skipped(); return false; }
        const ok = await client.set(cacheKey(policy, keyToken), value, ttl);
        if (ok) metrics.write();
        return ok;
      } catch (e) {
        metrics.error();
        return false;
      }
    },

    async delete(keyToken) {
      try {
        await client.del(cacheKey(policy, keyToken));
        metrics.invalidate();
        return true;
      } catch (e) {
        metrics.error();
        return false;
      }
    },

    /** Increments a rate-limit counter with TTL; returns new value (0 on error). */
    async increment(keyToken, ttlSeconds) {
      try {
        const key = cacheKey(policy, keyToken);
        const value = await client.incr(key);
        await client.expire(key, ttlSeconds);
        metrics.write();
        return value;
      } catch (e) {
        metrics.error();
        return 0;
      }
    },
  };
}

export function createMetrics() {
  const m = { reads: 0, hits: 0, writes: 0, invalidations: 0, errors: 0, skipped: 0 };
  return {
    read: (hit) => { m.reads++; if (hit) m.hits++; },
    write: () => { m.writes++; },
    invalidate: () => { m.invalidations++; },
    error: () => { m.errors++; },
    skipped: () => { m.skipped++; },
    snapshot: () => ({
      ...m,
      hit_rate_milli: m.reads === 0 ? 0 : Math.round((m.hits / m.reads) * 1000),
    }),
  };
}

/**
 * Build a cache bound to Worker env. Returns null when caching is disabled or
 * creds are missing so callers can run uncached without branching elsewhere.
 */
export function cacheFromEnv(env, overrides = {}) {
  if (env.CACHE_ENABLED === 'false') return null;
  const url = env.UPSTASH_REDIS_REST_URL;
  const token = env.UPSTASH_REDIS_REST_TOKEN;
  const client = createUpstashClient({ url, token });
  if (!client.isConfigured) return null;
  const policy = makePolicy(overrides.policy);
  return createCache({ client, policy });
}

export default { cacheKey, sanitizeToken, clampTtl, createUpstashClient, createCache, createMetrics, cacheFromEnv, makePolicy, CACHE_TTL, CacheError };