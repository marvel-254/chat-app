# Upstash Redis Setup + Edge Function Secrets Runbook

This runbook wires the server-side `cached-reads` Edge Function to an Upstash
Redis database. **Server-side only.** Supabase stays authoritative; Redis is an
optimization and its failure never changes the response (falls back to Supabase).

The Edge Function reads exactly these secrets (verified from source):
- `UPSTASH_REDIS_REST_URL`  → `https://<region>-<db-id>.upstash.io`
- `UPSTASH_REDIS_REST_TOKEN` → Upstash REST access token
- `CACHE_ENABLED`           → `true` (or `false` to disable caching)
- `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_ANON_KEY` → Supabase
  project auto-provided by the Edge Function runtime; **do not set these manually**.

> ⚠️ Never put `UPSTASH_REDIS_REST_URL/TOKEN` in Flutter/web build config, the
> APK, or any client bundle. They live only as Edge Function secrets.

---

## Step 1 — Create the Upstash Redis database

1. Go to **https://console.upstash.com** and sign up / log in.
2. Click **Create Database**.
3. Choose:
   - **Name:** `bro-chat-cache`
   - **Region:** pick the region closest to your Supabase region (e.g. `us-east-1`
     or `eu-central-1`). Latency to Supabase matters; picking a far region adds
     ~tens of ms per command and undermines the point of the cache.
   - **Type:** Redis (not Kafka/Valkey-cluster) — use the standard **Upstash Redis**.
4. After creation, open the database → **Details** / **REST API** tab. You will see:
   - **REST URL** like `https://abc123-default.upstash.io` (or `...-eu1.upstash.io`)
   - **REST TOKEN** like `AX...` (a long string). Click **Show** / **Copy**.

Copy both values into a scratch note (do **not** commit them).

### Optional: sanity-test the connection before touching Supabase

From your machine (must have network access to Upstash):

```bash
# Set these to the values you copied:
export UPSTASH_REDIS_REST_URL="https://<region>-<db-id>.upstash.io"
export UPSTASH_REDIS_REST_TOKEN="<paste-token>"

# PING should return "Pong":
curl -s -X POST "$UPSTASH_REDIS_REST_URL" \
  -H "Authorization: Bearer $UPSTASH_REDIS_REST_TOKEN" \
  -H "Content-Type: application/json" \
  -d '["PING"]'

# SET then GET (EX seconds) to confirm TTL:
curl -s -X POST "$UPSTASH_REDIS_REST_URL" \
  -H "Authorization: Bearer $UPSTASH_REDIS_REST_TOKEN" \
  -H "Content-Type: application/json" \
  -d '["SET","bro:probe","ok","EX","60"]'

curl -s -X POST "$UPSTASH_REDIS_REST_URL" \
  -H "Authorization: Bearer $UPSTASH_REDIS_REST_TOKEN" \
  -H "Content-Type: application/json" \
  -d '["GET","bro:probe"]'
# expected: "ok"
```

If PING returns `Pong` and GET returns `ok`, the URL/token are correct.

> Free tier: limited commands/month and command-count limits. The Edge Function
> issues ~1–2 commands per cache miss and 1 per hit. Watch **Usage** in the
> console; the default plan is fine for light traffic, check limits before a
> large launch.

---

## Step 2 — Set the Edge Function secrets

You have two options. Use whichever you have access to.

### Option A — Supabase CLI (recommended if you have a project token)

1. Get a **Supabase access token** from https://supabase.com/dashboard/account/tokens
   (Account → Access Tokens → Generate new token).
2. Link the repo to the production project (once):
   ```bash
   cd /path/to/chat_app
   supabase link --project-ref dbfgyehzgrmsajpwydps
   ```
   It will ask for your **database password** (the one from Project Settings →
   Database → Database password, not the access token). This is only used for
   `supabase db push`; the function secrets below do **not** need it.
3. Set the secrets:
   ```bash
   supabase secrets set \
     UPSTASH_REDIS_REST_URL="https://<region>-<db-id>.upstash.io" \
     UPSTASH_REDIS_REST_TOKEN="<paste-token>" \
     CACHE_ENABLED="true"
   ```
   Notes:
   - `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_ANON_KEY` are injected
     by the Edge runtime — do **not** set them.
   - Values containing `$` or quotes should be single-quoted to avoid shell
     expansion: `supabase secrets set 'UPSTASH_REDIS_REST_TOKEN=...'`.
4. Verify:
   ```bash
   supabase secrets list
   ```
   You should see the three keys (the CLI masks values). If `CACHE_ENABLED` is
   missing, the function runs with cache disabled and still works (direct
   Supabase) — but enable it to get the benefit.

### Option B — Supabase Dashboard (no CLI)

1. Dashboard → **Project Settings** → **Secrets** (or **Edge Functions → Secrets**
   depending on your UI version).
2. Add:
   - `UPSTASH_REDIS_REST_URL` = your REST URL
   - `UPSTASH_REDIS_REST_TOKEN` = your REST token
   - `CACHE_ENABLED` = `true`
3. Save. (Secrets apply on the next deploy/invocation; Supabase typically picks
   them up for new requests immediately, but redeploying the function is safest.)

### Option C — Local Supabase (docker) for dev only

If you run `supabase start` locally with a Redis-compatible setup, the Edge
runtime does **not** auto-provide Upstash. For local dev either:
- set the same three secrets via `supabase secrets set` against your local stack
  and point `UPSTASH_REDIS_REST_URL` at a local Redis proxy that speaks the
  Upstash REST protocol (there is no built-in local Upstash), **or**
- set `CACHE_ENABLED=false` locally and test the Supabase-fallback path directly.

Do **not** point local dev at production credentials.

---

## Step 3 — Deploy the Edge Function

The `cached-reads` function is part of the repo's `supabase/functions/`.

```bash
cd /path/to/chat_app
supabase functions deploy cached-reads
```

This builds (Deno) and deploys. If CI already deploys from `main`, ensure this
branch/commit is what you deploy. Confirm the deploy succeeds (deno build).

After deploy, smoke-test the routes **without** cache first (should still work):

```bash
# Health (GET)
curl -s "https://dbfgyehzgrmsajpwydps.supabase.co/functions/v1/cached-reads/health" \
  -H "apikey: $SUPABASE_ANON_KEY" \
  -H "Authorization: Bearer $SUPABASE_ANON_KEY"

# Expect JSON with "status":"ok" (cache enabled) or "cache_disabled"
# and a "metrics" block.
```

Then test a cached read. Note: the function requires an authenticated user for
data reads in production (it uses the service role server-side, but the route is
meant to be called by the client with the user's session). For a pure smoke
test, hitting a data route unauthenticated may return 401/403 depending on your
Edge Function JWT settings — that is expected, not a Redis failure.

To test the cache path end-to-end, call from the Flutter app (or a script that
carries a valid user session) so the profile/group/feed routes return data.
First call = miss (populates Redis), second call within TTL = hit. Check
`/metrics` (`hits` increasing, `reads` increasing, `errors` staying low).

---

## Step 4 — Verify the cache is actually being used

1. Call a profile/group/feed route twice with the same inputs.
2. `GET /functions/v1/cached-reads/metrics` (or the Dart `health()`/metrics) and
   watch `hits` increase and `errors` stay near 0.
3. Hit-rate should climb on repeated reads of the same key within TTL.
4. Simulate fallback: temporarily set `CACHE_ENABLED=false` (or point
   `UPSTASH_REDIS_REST_URL` at a bogus host in a canary) and confirm responses
   still succeed via Supabase and `cache_disabled`/miss metrics appear.

---

## ✅ Status on this machine (2026-12-22) — already executed for project `nyx` (`dbfgyehzgrmsajpwydps`)

What was actually done (reproducible):

1. Linked the worktree: `supabase link --project-ref dbfgyehzgrmsajpwydps` → **linked to nyx (production)**.
2. Verified existing secrets via `supabase secrets list`: `SUPABASE_URL`,
   `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY` already present (left untouched);
   no Upstash/CACHE_ENABLED secrets existed.
3. Set the three new secrets (values not echoed; CLI masks them):
   ```bash
   supabase secrets set --yes \
     UPSTASH_REDIS_REST_URL="https://casual-fox-87521.upstash.io" \
     UPSTASH_REDIS_REST_TOKEN="<token>" \
     CACHE_ENABLED=true
   ```
   → `count: 3`. `supabase secrets list` shows all three names present.
4. Verified the credentials against the hosted Upstash REST API (server-side):
   - `["PING"]` → `{"result":"PONG"}`
   - `["SET","bro:probe","ok","EX","60"]` → `OK`; `["GET","bro:probe"]` → `"ok"`; cleanup `DEL` → `1`.
   → **credentials valid.**
5. Added `[functions.cached-reads] verify_jwt = true` to `supabase/config.toml`.
6. Deployed: `supabase functions deploy cached-reads --yes` → **ACTIVE, version 1**.
   `supabase functions list` shows `cached-reads` ACTIVE on nyx.
7. Smoke test `GET /functions/v1/cached-reads/health` with the anon key →
   **HTTP 401 `UNAUTHORIZED_INVALID_JWT_FORMAT`**. This is the **platform JWT gate**
   (function has `verify_jwt = true`), not a handler/Upstash error. To exercise
   the handler you need a real user access token (the Flutter client sends one).

Notes / to finish:
- The handler's `/health` is unauthenticated *inside* the function, but the
  `verify_jwt = true` gateway blocks anonymous calls. If you want an
  unauthenticated uptime check, either call it with a user token or temporarily
  set `verify_jwt = false` for the health route (not recommended for a data
  function — would need a separate public health function).
- **Rotate the Upstash token** if it was ever exposed outside a trusted channel
  (it was shared in chat during setup): Upstash console → DB → REST API → reset
  token, then `supabase secrets set UPSTASH_REDIS_REST_TOKEN='<new>'`.
- The Dart client now **does** fall back: `getProfile` retries the direct Supabase
  `visible_profiles` read (`Supa.getProfile`) when the function errors or is
  unavailable, and never throws (404 → `null`). `getGroup`/`getFeed` degrade to
  `null`/an empty page (not a throw) so the caller keeps rendering; the
  authoritative group path remains `Groups.getGroup` (the `get_group` RPC).
  Invalidations are fire-and-forget and swallow failures — a missed invalidate
  is bounded by the per-namespace TTL.
  If the Edge Function is down/misconfigured, callers see data (or null/empty)
  rather than an error.

## Step 5 — Invalidation & rollout (see also REDIS_CACHE_OPS.md)

- This Phase B serves **reads** with a `read-through` cache plus an explicit
  `invalidate` action (`{"action":"invalidate","namespace":"profiles","token":"u:<id>"}`).
- Invalidate after profile/group edits and feed changes, or bump the global key
  version (not wired as an env here — would require a code change to read a
  `CACHE_VERSION` env; currently version is hardcoded `1` in `cache_core.ts`).
- TTLs: profiles/groups 600s (max 1800), feed 45s (max 120), presence 10s, etc.
- Instant disable: set `CACHE_ENABLED=false` and redeploy/restart — Supabase
  remains authoritative.

### Rollback

1. `supabase secrets set CACHE_ENABLED=false` (or remove the secrets) → cache
   bypassed; existing keys expire by TTL.
2. If the function itself misbehaves: `supabase functions delete cached-reads`
   (or redeploy the previous version). Clients degrade safely: `getProfile` falls
   back to Supabase, `getGroup`/`getFeed` return `null`/empty (no throw) — see
   "Caveats".
3. No DB migration is involved; flushing Upstash (console) is safe and
   non-destructive to data.

---

## Caveats / known gaps to close before broad rollout

1. **Client fallback (implemented 2026-12-22):** `getProfile` falls back to the
   direct Supabase `visible_profiles` read; `getGroup`/`getFeed` return
   `null`/an empty page without throwing. Invalidation is fire-and-forget.
   See "Invalidation & rollout".
2. **Invalidation on writes:** writes are not auto-invalidating in this phase.
   Ensure screens call `invalidateProfile`/`invalidateGroup`/`invalidateFeed`
   after mutations, or accept stale reads up to TTL.
3. **`CACHE_VERSION` env:** `cache_core.ts` hardcodes version `1` (in
   `createCache(client, metrics)` default). If you want version-bump invalidation
   via env, read it in `cacheFromEnv`/`index.ts` and pass it in.
4. **Deno check in CI:** `deno` isn't installed in the sandbox, so the Edge
   Function was validated by Node tests for pure logic + `flutter analyze` for
   the client — but `deno check supabase/functions/*/index.ts` must pass in CI
   before merge. If CI flags a type error in `index.ts`/`cache_core.ts`, fix
   there (the pure logic is Node-tested and green).
5. **Secrets in git:** never commit real token values. `.env.example` uses
   placeholders. Add `UPSTASH_REDIS_REST_TOKEN` to your secret scanner rules.