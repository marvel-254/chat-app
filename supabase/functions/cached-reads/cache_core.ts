// Pure, dependency-free caching logic shared by the cached-reads Edge Function.
// Kept separate so it can be unit-tested under Node (no Deno runtime needed).

const KEY_PREFIX = "bro";
const MAX_KEY_FRAGMENT = 120;
const TOKEN_RE = /^[A-Za-z0-9._:-]+$/;

export class CacheError extends Error {
  constructor(message: string, cause?: unknown) {
    super(message);
    this.name = "CacheError";
    this.cause = cause;
  }
}

export function sanitizeToken(input: string, maxLength = MAX_KEY_FRAGMENT): string {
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

export function cacheKey(namespace: string, version: number, token: string): string {
  return `${KEY_PREFIX}:v${version}:${sanitizeToken(namespace)}:${sanitizeToken(token)}`;
}

export const CACHE_TTL = Object.freeze({
  presence: 10,
  typing: 3,
  rateLimit: 60,
  profiles: 600,
  groups: 600,
  feed: 45,
  thumbnails: 21600,
} as const);

export const MAX_TTL = Object.freeze({
  presence: 10,
  typing: 3,
  rateLimit: 60,
  profiles: 1800,
  groups: 1800,
  feed: 120,
  thumbnails: 86400,
} as const);

export function clampTtl(namespace: string, requested: number): number {
  if (!(requested > 0)) return 0;
  const limit = (MAX_TTL as Record<string, number>)[namespace] ?? requested;
  return Math.min(requested, limit);
}

export interface CachePolicy {
  namespace: string;
  version: number;
  defaultTtl: number;
  maxTtl: number;
}

const DEFAULT_POLICY: CachePolicy = Object.freeze({
  namespace: "default",
  version: 1,
  defaultTtl: CACHE_TTL.profiles,
  maxTtl: MAX_TTL.profiles,
});

export function makePolicy(overrides: Partial<CachePolicy> = {}): CachePolicy {
  return {
    namespace: overrides.namespace ?? DEFAULT_POLICY.namespace,
    version: overrides.version ?? DEFAULT_POLICY.version,
    defaultTtl: overrides.defaultTtl ?? DEFAULT_POLICY.defaultTtl,
    maxTtl: overrides.maxTtl ?? DEFAULT_POLICY.maxTtl,
  };
}

export interface UpstashClient {
  isConfigured: boolean;
  get(key: string): Promise<string | null>;
  set(key: string, value: string, ttlSeconds: number): Promise<boolean>;
  del(...keys: string[]): Promise<number>;
  incr(key: string): Promise<number>;
  expire(key: string, ttlSeconds: number): Promise<number>;
}

export function createUpstashClient(
  url: string | undefined,
  token: string | undefined,
  timeoutMs = 3000,
): UpstashClient {
  if (!url || !token) {
    return {
      isConfigured: false,
      async get() { return null; },
      async set() { return false; },
      async del() { return 0; },
      async incr() { return 0; },
      async expire() { return 0; },
    };
  }

  async function execute(command: (string | number)[]) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    try {
      // Narrow the closure-captured url/token to string (guaranteed by the
      // isConfigured guard above) so fetch() accepts it.
      const redisUrl: string = url as string;
      const res = await fetch(redisUrl, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${token}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(command),
        signal: controller.signal,
      });
      if (!res.ok) throw new CacheError(`upstash responded ${res.status}`);
      const payload = await res.json();
      if (payload && typeof payload === "object" && "error" in payload && payload.error) {
        throw new CacheError(`upstash error: ${payload.error}`);
      }
      return payload && "result" in payload ? payload.result : payload;
    } catch (e) {
      if (e instanceof CacheError) throw e;
      throw new CacheError("upstash transport failed", e);
    } finally {
      clearTimeout(timer);
    }
  }

  return {
    isConfigured: true,
    async get(key: string) {
      return execute(["GET", key]);
    },
    async set(key: string, value: string, ttlSeconds: number) {
      const args: (string | number)[] = ["SET", key, value];
      if (ttlSeconds && ttlSeconds > 0) args.push("EX", Math.ceil(ttlSeconds));
      const r = await execute(args);
      return r === "OK";
    },
    async del(...keys: string[]) {
      if (keys.length === 0) return 0;
      const r = await execute(["DEL", ...keys]);
      return typeof r === "number" ? r : 0;
    },
    async incr(key: string) {
      const r = await execute(["INCR", key]);
      return typeof r === "number" ? r : 0;
    },
    async expire(key: string, ttlSeconds: number) {
      const r = await execute(["EXPIRE", key, Math.ceil(ttlSeconds)]);
      return typeof r === "number" ? r : 0;
    },
  };
}

export function backoffDelay(attempt: number, base = 200, cap = 4000, jitter = 0.5): number {
  const shift = Math.min(Math.max(attempt - 1, 0), 20);
  const capped = Math.min(base * 2 ** shift, cap);
  if (jitter <= 0) return capped;
  const delta = capped * jitter * (Math.random() * 2 - 1);
  return Math.max(0, Math.min(cap, Math.round(capped + delta)));
}

export interface Metrics {
  reads: number;
  hits: number;
  writes: number;
  invalidations: number;
  errors: number;
  skipped: number;
}

export function createMetrics(): Metrics {
  return { reads: 0, hits: 0, writes: 0, invalidations: 0, errors: 0, skipped: 0 };
}

export function recordRead(m: Metrics, hit: boolean) {
  m.reads++;
  if (hit) m.hits++;
}

export function recordWrite(m: Metrics) { m.writes++; }
export function recordInvalidate(m: Metrics) { m.invalidations++; }
export function recordError(m: Metrics) { m.errors++; }
export function recordSkipped(m: Metrics) { m.skipped++; }

export function snapshot(m: Metrics) {
  return {
    ...m,
    hit_rate_milli: m.reads === 0 ? 0 : Math.round((m.hits / m.reads) * 1000),
  };
}

// In-flight map for single-flight coalescing (stampede guard), per facade instance.
export interface CacheFacade {
  metrics: Metrics;
  get(namespace: string, token: string, upstream: () => Promise<string | null>): Promise<string | null>;
  set(namespace: string, token: string, value: string, ttlSeconds: number): Promise<boolean>;
  delete(namespace: string, token: string): Promise<boolean>;
  increment(namespace: string, token: string, ttlSeconds: number): Promise<number>;
}

/// Policy for a namespace: TTLs come from the per-namespace tables.
export function namespacePolicy(namespace: string, version = 1): CachePolicy {
  const ttl = (CACHE_TTL as Record<string, number>)[namespace] ?? CACHE_TTL.profiles;
  const maxTtl = (MAX_TTL as Record<string, number>)[namespace] ?? MAX_TTL.profiles;
  return { namespace, version, defaultTtl: ttl, maxTtl };
}

export function createCache(
  client: UpstashClient,
  metrics: Metrics,
  version = 1,
): CacheFacade {
  const inFlight = new Map<string, Promise<unknown>>();

  async function load(
    key: string,
    namespace: string,
    upstream: () => Promise<string | null>,
  ): Promise<string | null> {
    if (inFlight.has(key)) return inFlight.get(key) as Promise<string | null>;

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
          const defaultTtl = (CACHE_TTL as Record<string, number>)[namespace] ?? CACHE_TTL.profiles;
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
    async get(namespace: string, token: string, upstream: () => Promise<string | null>) {
      const pol = namespacePolicy(namespace, version);
      const key = cacheKey(pol.namespace, pol.version, token);
      return load(key, namespace, upstream);
    },
    async set(namespace: string, token: string, value: string, ttlSeconds: number) {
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
    async delete(namespace: string, token: string) {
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
    async increment(namespace: string, token: string, ttlSeconds: number) {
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

export function cacheFromEnv(env: Record<string, string | undefined>): CacheFacade | null {
  if (env.CACHE_ENABLED === "false") return null;
  const client = createUpstashClient(env.UPSTASH_REDIS_REST_URL, env.UPSTASH_REDIS_REST_TOKEN);
  if (!client.isConfigured) return null;
  return createCache(client, createMetrics());
}