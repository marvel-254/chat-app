# Upstash Redis — Server-Side Cache: Setup, TTLs, Invalidation, Ops

This layer is **server-side only**. It is optimization, never a source of truth.
Supabase (with RLS) remains authoritative; Realtime/Storage/Auth are untouched.

## 1. Topology

```
Flutter (Android/Web)
  └─ Supabase client (authoritative, RLS, Realtime/Storage)   [unchanged]
        └─ (optional) server cache proxy: Supabase Edge Function or existing
           api/ Vercel Node handler   ──► Upstash Redis (REST, server creds)
```

Rules enforced by this design:

- The Flutter app and web bundle **never** receive `UPSTASH_REDIS_REST_URL/TOKEN`.
  The transport guard (`upstashTransportFromEnvironment`) throws if credentials
  are detected in a web build.
- Redis is reached only by server code (`lib/services/cache/` is server-only by
  convention and has no client wiring). A future Edge Function would be
  TypeScript/Deno and mirror the same semantics.
- If Redis is down, misconfigured, or rate-limited, every read returns a miss
  and the caller uses the Supabase response. Nothing in the app depends on Redis.

## 2. Environment variables (server side only)

```
UPSTASH_REDIS_REST_URL=https://<region>-<id>.upstash.io
UPSTASH_REDIS_REST_TOKEN=<secret>
CACHE_ENABLED=true            # feature flag; false disables all caching
CACHE_VERSION_BUMP=0          # manual namespace invalidation knob
```

- Store these in the host's secret store (Supabase Edge Function secrets or the
  Vercel project's server-only env). Never in `.env` committed to git, never in
  `lib/`, never in web assets.
- `.env.example` should list them as "server-only — do not expose to client".

## 3. TTL and invalidation matrix

| Namespace | Default TTL | Max TTL | Invalidate when |
|---|---|---|---|
| `presence` | 10 s | 10 s | always TTL; presence is ephemeral |
| `typing` | 3 s | 3 s | TTL only (transient) |
| `rate` (limits) | 1 min | 1 min | TTL only |
| `profiles` (metadata: id, display name, avatar ref, privacy flags) | 10 min | 30 min | profile update → `bumpVersion`/delete by user id |
| `groups` (metadata, membership summary, config) | 10 min | 30 min | membership/permission change → bump/delete |
| `feed` (page cursor → ordered post ids/metadata) | 45 s | 2 min | post create/edit/delete/react → invalidate affected page/tags |
| `thumbnails` (media metadata, not bytes) | 6 h | 24 h | new upload version (key includes version) |

Rules:

- **Never cache message bodies** (including E2EE plaintext) in Redis. Messages
  live in Supabase; the client uses its existing encrypted local cache/outbox.
- **Never cache private attachment bytes.** Media is fetched from Supabase
  Storage with the caller's session and uses browser/OS HTTP cache keyed by
  object version.
- **Never cache authorization decisions.** A cache entry is only valid for the
  principal the server intended; on permission/membership change, invalidate.
  Do not key a cached row by anything the client controls without scope.
- Cache keys are `bro:v{version}:{namespace}:{sanitized token}`. Bumping
  `version` atomically invalidates a namespace. Tokens include user/conversation
  ids for cross-account isolation.
- Writes are best-effort; a failed write must not surface to the user.

## 4. Failure handling / fallback

| Failure | Behavior |
|---|---|
| Redis unreachable/timeout | `CacheException` after retries → treated as miss → Supabase |
| Invalid credentials (401/403) | Not retried indefinitely; treated as miss + error metric; optionally auto-disable cache |
| Rate limits (429) | Retry with backoff+jitter up to max; then miss. Monitor command consumption. |
| Corrupt/expired payload | Treated as miss; revalidate from Supabase |
| Single-flight in-flight request | Shared by concurrent callers for the same scoped key (stampede guard) |

Retry policy: 3 attempts, exponential backoff (200 ms base, 4 s cap) with 50%
jitter, 2–3 s per-command timeout. All configurable in `cache_core.dart`.

## 5. Monitoring (lightweight, no PII)

`CacheMetrics` tracks reads/hits/hit-rate/writes/invalidations/errors/
invalid-payloads/skipped-no-TTL, plus namespace counters. Export to your
existing telemetry (Sentry/Logfire) as counters/gauges only — never log values,
tokens, or message content.

Recommended alerts: error rate > 5% over 5 min, hit-rate collapse, p95 command
latency, and Upstash command-usage near plan limits.

## 6. Rollout

1. Enable flag in staging with cache off (`CACHE_ENABLED=false`) → verify no
   behavior change (Redis simply not used).
2. Enable on a safe namespace (e.g. `profiles` read-through) with a short TTL.
3. Watch error/hit-rate; confirm Supabase fallback under simulated outage
   (point transport at unreachable URL in a canary).
4. Roll out feed pages last; ensure write-path invalidation is wired before
   enabling aggressive caching.
5. Remove the feature flag to disable instantly (bypass reads/writes; Supabase
   remains authoritative).

## 7. Rollback

- Set `CACHE_ENABLED=false` (or redeploy without the proxy route) → all cache
  reads/writes bypass; existing keys are simply ignored/expire by TTL.
- No schema migration is required for this layer (it is not a database).
- To purge all cache keys, bump the global version or flush the Upstash DB via
  its console (server-side only). Deleting keys has no effect on Supabase data.

## 8. What is deliberately NOT done here

- No client-side Redis, no credentials in the app, no Redis-as-message-store.
- No Drift/SQLite: `LocalCache` + `MessageOutbox` already satisfy offline
  reads/sends; adding a second local DB would duplicate state.
- No authorization decisions cached; no private media bytes in Redis.

## 9. Verification status (as of this commit)

- `flutter analyze lib/services/cache test/cache` → **No issues found**.
- `flutter test test/cache` → **25/25 passed** (cache_core: policy keys/sanitize/
  TTL clamp/encode, retry backoff+jitter+caps, single-flight (1 upstream for 3
  callers), distinct keys, retry-then-succeed, give-up, timeout, Upstash
  envelope parse, HTTP 500 → `CacheException`; bro_cache: set/get round-trip,
  miss fallback + counters, Redis failure → fallback + error counter, zero-TTL
  no-op, TTL clamp, delete, exists, incrementWithTtl, corrupt payload → miss +
  invalid counter, metrics snapshot, namespace isolation).
- Cloudflare Worker `node --test index.test.mjs cache.test.mjs` → **20/20
  passed** (14 new cache tests + 6 pre-existing storage tests, no regression).
  CI (`supabase.yml`) runs both in the same job.

Known fixed defects found by these tests (kept as regression guards):
- singleton hang in `CacheOperationRunner` (fixed by explicit `Completer`
  instead of `whenComplete`-derived future);
- Upstash command-array protocol (`GET`/`SET`/`DEL`/`INCR` pipelines, flat
  `SET ... EX n`) — the earlier map-shaped commands were not valid REST commands;
- corrupt payload returning `null` instead of the caller fallback;
- `incrementWithTtl` reading the wrong pipeline element (EXPIRE instead of INCR).