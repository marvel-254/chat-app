# Bro — Phase 1: Architecture & Performance Audit (Redis integration scope)

Date: 2026-12-21
Branch: `feat/upstash-redis-integration` (worktree `/tmp/opencode/bro-redis-upstash`)
Base: `7b0576f` (perf merge on `main`)

> This phase is audit-only. No production behavior is changed. Findings below are
> code-evidenced; no timings are invented. Device profiling still requires a
> physical device (see §6).

## 1. Repository shape

- Flutter app (Android/Web) + Supabase (DB, Auth, Realtime, Storage, Edge Functions).
- 170 Dart files under `lib/` (~52.8k lines), plus:
  - `lib/services/supabase.dart` (~2.7k) — all data access + streams.
  - `lib/screens/chat/chat_screen.dart` (~8.5k) — message list UI.
  - `api/` — Vercel Node edge handlers (downloads proxy, health).
  - `supabase/functions/` — Edge Functions (push, livekit-token, delete-account, health).
  - `supabase/migrations/` — additive migrations only; no destructive changes used.

## 2. Existing caching & local persistence (must not be duplicated)

| Mechanism | File | Scope | Notes |
|---|---|---|---|
| Encrypted local conversation cache | `lib/services/local_cache.dart` | conversations + recent messages (200), drafts | SharedPreferences + AES-256-GCM (`EncryptedStore`, key in secure storage), AAD = per-account key |
| Message outbox | `lib/services/message_outbox.dart` | pending/failed sends, encrypted, + `OfflineBlobStore` for attachments | queue with `sending→sent/failed→queued` |
| Indexed/stream caches | `lib/services/keyed_stream_cache.dart` | broadcast controller per key (conversations/messages) | ref-counted, released on last cancel, cleared on sign-out |
| Conversation/message streams | `lib/services/supabase.dart` | realtime + 60s/30s polls, enrichment | dedupe by id+updated_at+expires_at, read-burst debounce |
| Images | `lib/widgets/cached_image.dart` | `CachedNetworkImageProvider` mem/disk cache, decode caps | per-platform browser vs OS cache differs |
| Presence | `lib/services/presence.dart` | per-peer listenables + 12s poll fallback | per-peer scoping from perf merge |

**Conclusion:** local-first offline reads, offline sends, stream dedupe and
presence scoping already exist and are green. The gap for this brief is:
(a) a server-side shared cache layer (Upstash) for cross-device / cold-start /
heavy reads, and (b) explicit TTLs, invalidation, observability, and Redis
outage fallback wiring. Do **not** add Drift/SQLite now — `LocalCache` +
outbox already satisfy the offline requirements for the current data set;
adding a second local DB would violate "do not introduce a second local
database."

## 3. Security/privacy constraints discovered

- E2EE content is ciphertext in `messages.content` (codec `LegacyMessageCodec`);
  plaintext only when not E2EE. **Redis must never cache message plaintext or
  any message body.** Server-side cache keys may hold non-sensitive metadata
  (profile display names, group metadata) only for principals the server
  already can serve, keyed by user/conversation scope and never by client
  input alone.
- All data access goes through Supabase RLS / SECURITY DEFINER RPCs. Redis is
  not authorized: a cache hit is only safe for data the server would serve to
  the caller now, and must be invalidated on permission change.
- Storage is authenticated (private buckets, signed URLs on read). Media must
  use browser/OS cache keyed by object version; no server Redis caching of
  private attachments.
- No Upstash credentials may ship in Flutter/web assets or public env. All
  Redis calls happen server-side (Edge Function / proxy).

## 4. Bottlenecks (code evidence; perf merge already fixed 3.1–3.4)

1. **Cold / cross-device reads**: each device re-fetches conversation lists and
   message histories from Supabase; no shared server cache layer.
2. **List hot paths** (fixed in prior branch): global presence fan-out (now
   per-peer), full-list re-emit per realtime event (now deduped), O(n²) reply
   resolution (now map-based), duplicate conversation streams (now shared).
3. **Presence/incoming-call polling**: 12s presence poll, 30s message-requests
   poll, 15s call reconcile, 12s recent-calls refresh. These are client-side
   timers; a server-side short-TTL presence key can replace some polling in a
   later phase without changing signaling latency (typing/calls stay realtime).
4. **Storage/media**: image decode caps exist; no explicit thumbnail service
   yet. Full-res downloads for small avatars remain a possible optimization.

## 5. Target architecture for this brief (server-side only)

```
Flutter (Android/Web)
  └─ Supabase client (authoritative, RLS, Realtime)   [unchanged path]
        └─ optional: server cache proxy (Supabase Edge Function or existing
           Vercel api/ proxy)  ──► Upstash Redis (REST, server creds only)
```

- Redis is strictly an **optimization layer**. On any error/timeout/limit the
  proxy returns the authoritative Supabase response (or the client's normal
  Supabase path). Redis never replaces Supabase.
- Client never holds Upstash creds. `UPSTASH_REDIS_REST_URL/TOKEN` live in
  backend env only.
- Cacheable-by-default: profile/group metadata, feed pages, public-ish
  aggregates. **Never**: message bodies (incl. E2EE plaintext), private
  attachment bytes, authorization decisions after revocation, or anything the
  caller's RLS would not currently return.

## 6. What this sandbox cannot do

- No physical device / `flutter drive` harness → frame/startup/jank numbers
  require a device or `flutter run --profile`. Offline/outage behaviors are
  covered by unit tests and analysis, not device timings.
- `livekit_ffi` native build hook is network-dependent and was flaky in this
  sandbox; test runs may need a warm cache or retry. Not caused by these
  changes (pure Dart cache code has no native deps).

## 7. Proposed phases (this branch)

- Phase A (this branch, server cache): `CacheClient` abstraction (REST via
  `http` on server/Edge, or Dart for a future proxy) with timeouts, retries +
  jitter, singleflight/stampede guard, namespacing/versioning, TTLs per data
  type, metrics counters, graceful fallback. Unit-tested with a fake transport.
- Phase B (wiring): thin, opt-in cache read/write for safe endpoints (profile,
  group metadata, feed page) behind a feature flag, server-side only.
- Phase C (docs/ops): TTL/invalidation matrix, env setup, monitoring, rollback.
- Client local-first improvements are already largely in place; this branch
  documents and, where low-risk, adds cache-busting invalidation hooks rather
  than rewriting storage.

### 7.1 Phase B — implemented and verified (commit `158a82b`)

Scope and hard constraints carried into Phase B:
- **Server-side only.** `supabase/functions/cached-reads/index.ts` is the sole
  reader/writer. The Flutter client (`lib/services/cache/cached_reads_client.dart`)
  only invokes the Edge Function via the existing authenticated Supabase client
  (`Supa.client.functions.invoke` through `EdgeInvoker`). No Upstash credential
  ever reaches the client; the client imports no Redis code.
- **Supabase stays authoritative.** Every handler falls back to PostgREST
  (`fetchFromSupabase`) when the cache is disabled, empty, or errors. A Redis
  outage never blocks or alters the authoritative response.
- **No new data model.** No migrations, no RLS changes, no second local DB.
  Only profiles/groups/feed metadata (never message bodies, never private
  media bytes) are cached; writes do not exist in this phase (read-only caching
  + explicit `invalidate` action for future invalidation hooks).

Implementation notes:
- `cache_core.ts` holds all pure logic (namespaced/versioned keys
  `bro:v<version>:<namespace>:<token>`, per-namespace TTL/max TTL tables,
  single-flight, retry/backoff+jitter, metrics, graceful fallback) with **zero
  Deno-specific imports**, so it is unit-testable under Node. `index.ts` keeps
  only request handling + the PostgREST fallback and imports the logic from
  `cache_core.ts`.
- `cache_core.ts` uses the **exact same key/token scheme** as the Flutter
  `cache_core.dart` (Phase 1) for cross-checks, though Phase B serves through
  the Edge Function, not directly from the app.

Phase B verification (actual, not invented):

| Check | Command | Result |
|---|---|---|
| Dart analyze (cache package) | `flutter analyze lib/services/cache` | **No issues found** (after fixing unused imports + `FunctionException` import from `supabase_flutter`) |
| Dart cache tests | `flutter test test/cache` | **25/25 passed** |
| Node cache-core tests | `node --test supabase/functions/cached-reads/cache_core.test.mjs` | **15/15 passed** |
| Cloudflare Worker tests | `node --test cloudflare/storage/src/cache.test.mjs cloudflare/storage/src/index.test.mjs` | **20/20 passed** |
| Deno `check`/`test` for Edge Functions | `deno check supabase/functions/*/index.ts` / `deno test supabase/functions` | **Not runnable in this sandbox** — `deno` is not installed; CI (`supabase.yml`) runs these on push |

### 7.2 Client-side fallback — implemented (2026-12-22)

Following the Phase B wiring, the Dart client (`lib/services/cache/cached_reads_client.dart`) now degrades gracefully when the Edge Function is unavailable, instead of rethrowing:

- **`getProfile`** — on any non-404 error (5xx, network, JWT) it falls back to the authoritative direct-Supabase read (`Supa.getProfile` via the `visible_profiles` RLS view), injected as `profileFallback` for tests. A 404 returns `null` without falling back; a failed fallback also returns `null`. Never throws.
- **`getGroup`** — returns `null` on any error (the authoritative group path remains `Groups.getGroup`/`get_group` RPC). Never throws.
- **`getFeed`** — returns an empty page with a null cursor on any error, so paging stops instead of erroring. Never throws.
- **`invalidate*`** — fire-and-forget (`unawaited`), failures swallowed; a missed invalidate is bounded by the per-namespace TTL.
- **`health()`** — returns `{}` instead of throwing when the function is down.

Verified (`commit 959c649`): `flutter test test/cache/cached_reads_client_test.dart` → **16/16 passed** (function success, 404-without-fallback, 5xx fallback, non-`FunctionException` fallback, failed-fallback → null, group/feed error degradation, fire-and-forget invalidation incl. exact `u:$id`/`g:$id`/`feed:$cursor:20` tokens + namespaces, health grace). `dart analyze` on the client and test → **No issues found**.

Honest limitations:
- The Edge Function handler itself was **not** executed against live Supabase/Upstash in this sandbox (no credentials). Its correctness rests on: (a) it compiling (CI `deno check`), (b) its pure logic passing Node tests, and (c) the client passing Dart analysis/tests. Live deploy requires secrets
  (`UPSTASH_REDIS_REST_URL`, `UPSTASH_REDIS_REST_TOKEN`, `CACHE_ENABLED`) and an
  actual deploy + smoke test, which is a separate step.
- `index.ts` imports `type UpstashClient` from `cache_core.ts`; ensure `deno check`
  passes in CI (not runnable here).
