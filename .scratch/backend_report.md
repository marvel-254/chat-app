# Backend Edge Functions & Notifications Bug Report

Read-only investigation of Supabase Edge Functions under `supabase/functions/` and
their supporting SQL migrations.

---

## 1. [HIGH] Push delivery: `claim_bro_push` upserts deliveries with `ON CONFLICT ... DO NOTHING` — if a device token rotated *between* eligibility view and claim, the old token is **deleted** on 401/UNREGISTERED

**Files:**
- `supabase/functions/push-new-message/delivery.ts:75` (`classify` returns `"invalid"` on UNREGISTERED)
- `supabase/functions/push-new-message/index.ts:120-127` (deletes from `bro_push_devices` on `"invalid"`)

```typescript
if (outcome === "invalid") {
  const removed = await db.from("bro_push_devices").delete().eq(
    "id", job.device_id
  ).eq("token", job.token);
  if (removed.error) counts.ackFailed++;
  outcome = "discarded";
}
```

**Root cause in SQL (`push_delivery.sql`):**

The `bro_eligible_push` view joins `bro_push_devices` (current token) to
`bro_push_events` (pending events). The `claim_bro_push()` function inserts
into `bro_push_deliveries` with:

```sql
on conflict on constraint bro_push_deliveries_kind_source_id_event_day_device_id_key do nothing;
```

If the device *rotated its token* after the view was materialized but before
the delivery is processed, `claim_bro_push()` still sees the *old* `device_id`
in `bro_push_deliveries` (the row exists with the old token snapshot), and
FCM returns `UNREGISTERED` for the old token. The worker then **deletes the
device row** (matching both `id` AND `token`), which is correct — *but only if
the row still has that token*.

**Bug:** If the device re-registered with a *new* token between the initial
`claim_bro_push()` and the FCM call, the delete's `.eq("token", job.token)`
fails to match the new token — the stale row survives, and the new token is
never used for this event. Worse: the `UNREGISTERED` 401 from FCM for the old
token also invalidates `cachedAccessToken` (`cachedAccessToken = null`), but
the next delivery in the same batch uses the now-stale `access` variable — a
second 401 loop is likely.

**Severity:** High. Token rotation causes lost notifications and wasted retries
until the 45-day staleness expiry.

---

## 2. [MEDIUM] Push worker: `cachedAccessToken` not re-fetched on 401 mid-batch

**File:** `supabase/functions/push-new-message/index.ts:108`

```typescript
if (response.status === 401) cachedAccessToken = null;
```

`access` is captured *before* the batch loop (`const access = await
firebaseAccessToken(account);`). If the first delivery gets 401 (token expired
or revoked), `cachedAccessToken` is cleared but `access` is **not refreshed**.
Subsequent deliveries in the same batch use the stale token → more 401s.

**Fix:** Re-fetch on 401, or move token fetch inside the delivery loop (with
caching). Low volume (max 8 concurrent) so perf hit is minimal.

---

## 3. [MEDIUM] `music-stream-proxy`: SSRF via `streamUrl` returned from upstream functions

**File:** `supabase/functions/music-stream-proxy/index.ts:62`

```typescript
const streamUrl = trackData.streamUrl || trackData.stream_url;
```

The function calls `audius-search` or `catalog-search` (Deezer/iTunes), gets a
`streamUrl`, and returns it **directly to the client**. The upstream functions
fetch from public APIs (Audius, Deezer, iTunes), but:

- Audius `stream.url` is provider-controlled; could be an internal URL
  (`http://169.254.169.254/...` metadata) if Audius is compromised.
- iTunes/Deezer preview URLs are from Apple/Deezer CDNs — generally safe.

The proxy does no validation that `streamUrl` is a public HTTPS URL from an
expected domain. A malicious/compromised upstream could return an internal
address → the *client* would fetch it (not the Edge Function), so SSRF impact
is on the client device, not the server. Still: the proxy should allowlist
expected domains (`audius.co`, `deezer.com`, `apple.com`, `cdn.*`) or at least
enforce `https:` + public IP.

**Severity:** Medium (client-side SSRF vector).

---

## 4. [LOW] `ai-chat` / `ai-admin`: No request signature / replay protection on admin RPC calls

**Files:**
- `supabase/functions/ai-admin/index.ts` (calls `is_ai_operator`, `ai_admin_status`, `ai_admin_rotate_key`)
- `supabase/functions/ai-chat/index.ts` (calls `ai_chat_reserve_turn`, `ai_chat_settle_turn`, `ai_chat_persist_turn`, `ai_chat_provider_key`)

All admin/quota RPCs are invoked with the **user's JWT** via the anon client
(`callerClient(token)`), and the SQL checks `auth.uid()` and `auth.jwt()->>'role' == 'service_role'` for quota functions. But the **admin RPCs** (`ai_admin_*`) are callable by *any authenticated user* who passes the `is_ai_operator` check — there is no additional proof that the request came from the Edge Function (vs. a direct PostgREST call from a malicious operator's session). An operator with a valid session could call `ai_admin_rotate_key` directly, bypassing the Edge Function's input validation (length 16-4096, non-whitespace). The SQL re-validates, so it's defense-in-depth, but the pattern is inconsistent: quota functions are `service_role` only.

**Severity:** Low (defense-in-depth gap).

---

## 5. [LOW] `call-turn`: Partial Cloudflare config (one of key/token set) returns 503 but exposes internal check

**File:** `supabase/functions/call-turn/index.ts:45-50`

```typescript
if (cloudflareKeyId || cloudflareApiToken) {
  if (!cloudflareKeyId || !cloudflareApiToken) {
    return reply(503, { error: "Relay not configured" });
  }
  ...
}
```

If exactly one of `CLOUDFLARE_TURN_KEY_ID` or `CLOUDFLARE_TURN_API_TOKEN` is
set, it returns 503 with `"Relay not configured"`. This distinguishes "both
missing" (falls through to self-hosted coturn path) from "partial config" — an
info leak about deployment config state. Minor, but consistent error messages
are better.

---

## 6. [LOW] `delete-account`: Storage cleanup uses recursive listing without depth/cycle guard

**File:** `supabase/functions/delete-account/index.ts:22-42` (`deleteStoragePrefix`)

```typescript
const folders = [prefix];
while (folders.length) {
  const folder = folders.pop()!;
  let offset = 0;
  while (true) {
    const { data, error } = await bucket.list(folder, { limit: 100, offset });
    ...
    for (const entry of data ?? []) {
      const path = `${folder}/${entry.name}`;
      if (entry.id == null && entry.metadata == null) folders.push(path);
      else files.push(path);
    }
    ...
  }
}
```

`bucket.list` on a folder with a **symlink-like object** (or a prefix that
lists itself) could cause infinite recursion. Supabase Storage doesn't support
symlinks, but a maliciously named object `foo/` inside `foo/` (i.e., empty
segment) could re-list the same prefix. The `entry.id == null &&
entry.metadata == null` check treats "folder-like" entries as prefixes to
recurse into — if an object has no metadata (possible for zero-byte placeholder
objects), it recurses. No `maxDepth` or `seen` set.

**Severity:** Low (requires crafted storage state; unlikely but possible DoS on
account deletion).

---

## 7. [LOW] `youtube-search` / `catalog-search`: No rate-limiting on provider API keys

**Files:**
- `supabase/functions/youtube-search/index.ts` (uses `YOUTUBE_API_KEY`)
- `supabase/functions/catalog-search/index.ts` (no key, public APIs)

The YouTube Data API has strict quotas (10,000 units/day default). The Edge
Function has **no per-user or per-IP rate limit** — a single user can exhaust
the project's quota by spamming searches. The function caches results in
`discover_provider_cache`, but cache misses (new queries, `pageToken` paging)
hit the API directly.

**Severity:** Low (operational risk, not a security bug).

---

## 8. [INFO] `push-new-message`: `Retry-After` header parsing assumes seconds, but FCM may return HTTP-date

**File:** `supabase/functions/push-new-message/delivery.ts:28-35`

```typescript
const seconds = retryAfter !== null && /^\d+$/.test(retryAfter)
  ? Number(retryAfter) * 1000
  : retryAfter
  ? Date.parse(retryAfter) - now
  : 0;
```

FCM's `Retry-After` can be seconds (integer) or HTTP-date. The code handles
both, but `Date.parse` on an HTTP-date in the *past* (clock skew) yields a
negative delay → `Math.max(..., 0)` clamps to 0. That's correct behavior
(immediate retry), but the jitter/backoff minimum is 30s (`30_000 * 2 **
(attempt - 1)`). A past-date `Retry-After` effectively disables backoff for
that attempt. Minor.

---

## 9. [INFO] `ai-chat` handler: `reserveTurn`/`settleTurn` idempotency relies on `reservationId` — but client could replay same `conversationId` with *different* `reservationId`

The client generates `conversationId` (UUIDv4) and sends `saveHistory`. The
Edge Function calls `reserveTurn` which creates a reservation row. If the
client retries with the *same* `conversationId` but the reservation failed
(server 503), the client gets a new reservation on retry — that's fine. But
if the client *succeeds* and then replays the exact same request (same
`conversationId`, `messages`, `saveHistory`), the handler will call
`reserveTurn` again (new reservation), then `loadSavedConversation` (finds the
conversation), then `persistTurn` (uses the new `reservationId`). The SQL
`persist_turn` checks `r.id = p_reservation_id AND r.status = 'pending'` — the
old reservation is still 'pending' (never settled). The new reservation works,
the old one remains pending forever. The `ai_chat_reap_pending` cleanup job
(timeout-based) eventually cleans them. Minor leak.

---

## 10. [INFO] `audius-search`: `action: "track"` returns full track object including `streamUrl` — no auth check on the function itself

**File:** `supabase/functions/audius-search/index.ts:120-127`

```typescript
if (action === "track") {
  if (!query) return json({ error: "track id required" }, 400);
  const [data] = await audius(`tracks/${encodeURIComponent(query)}`);
  ...
}
```

The `audius-search` function has **no authentication** (no JWT verification).
Any caller can hit `action: "track"` and get `streamUrl` (signed Audius stream
URL). These URLs are time-limited and bound to the track, but they are
accessible without a BRO account. The `music-stream-proxy` *does* require auth
and calls this function, but the function itself is public. Intentional? If
stream URLs are meant to be gated, add auth.

---

## Most impactful

**Bug #1 — `push-new-message` token rotation race:** `claim_bro_push()` captures
a device token snapshot; if the token rotates before the FCM call, the
delivery fails with `UNREGISTERED`, the worker deletes the *old* token row
(because `delete().eq("id", job.device_id).eq("token", job.token)` matches the
old token), but the *new* token row (same `device_id`, different token) is not
used for this event → notification lost for this event. Combined with
`cachedAccessToken` not re-fetched on 401 (Bug #2), a token rotation can
cascade into multiple failed deliveries.
