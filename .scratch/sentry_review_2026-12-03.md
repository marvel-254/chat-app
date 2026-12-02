# Sentry Production Issue Review — omix-systems/bro

**Date:** 2026-12-03  
**Scope:** New unresolved issues since last review (2026-12-02). Current release: `bro@1.6.3+38`.

---

## New Issues Since Last Review

| Issue | Short ID | Title / Error | Count | Users | Severity | First Seen | Root Cause / Notes |
|-------|----------|---------------|-------|-------|----------|------------|-------------------|
| 165386672 | **BRO-1H** | `PostgrestException: Call unavailable (code 42501)` | 2 | 1 | **error** | 2026-12-02T23:08 | `start_bro_call`/`advance_bro_call` RLS guard: caller/callee not both participants, blocked, conversation not 1:1, or duplicate call params. Occurs when call row created with mismatched params or user blocked. |
| 164950281 | **BRO-1F** | `TimeoutException: YouTube player failed to initialize within 30 seconds` | 3 | 0 | **error** | 2026-12-01T09:23 | `youtube_player_iframe` `YoutubePlayerController.fromVideoId()` init timeout. Network/iframe load failure; no retry/backoff in `bro_discover_screen.dart:_syncPlayer()`. |
| 164469988 | **BRO-1B** | `PlatformException: WebAudioError — MEDIA_ELEMENT_ERROR: Format error (Code: 4)` | 11 | 0 | **error** | 2026-11-29T06:56 | `audioplayers` `AudioPlayer.setSource()` with unsupported URL/format. Likely bad external audio URL (voice note, Discover, etc.). No URL validation before play. |
| 165070282 | **BRO-1G** | `NoSuchMethodError: Null check operator used on a null value` | 1 | 1 | **fatal** | 2026-12-01T16:49 | Minified stack (`main.dart.js` only). Likely `_storageHeaders` null in `Supa._storageHeaders` (supabase.dart:33-37). **Fixed in ecc5522** (Dec 2) — null guard + throw added. Event predates fix; monitor for recurrence. |

---

## Previously Tracked Issues — Status Check

| Issue | Short ID | Status | Notes |
|-------|----------|--------|-------|
| 164765496 | BRO-1E | **Unfixed** | `GoError: There is nothing to pop` on `/call` route — unguarded `state.extra as Profile` cast. |
| 164006556 | BRO-1A | **Unfixed** | Same as BRO-1E (7 events). |
| 163624625 | BRO-12 | **Unfixed** | `Instance of 'X' is not a subtype of 'Y'` — router callback `state.extra as Profile` failing when extra is null/wrong type. |
| 163608771 | BRO-11 | **Partial fix** | `Stream has already been listened to` — `watchMessages` still uses single-subscription `StreamController.broadcast` per conversation; can re-listen on widget rebuild. |
| 162420322 | BRO-Q | **Unfixed** | `You need to specify the deviceId` — `_deviceId` null when calling `register_bro_push`. Race in `PushNotifications._refreshRegistration`. |
| 161726837 | BRO-9 | **Unfixed** | `type 'CircleMember' is not a subtype of 'Map<String,dynamic>'` — `circle_detail_screen.dart` casts RPC row directly; RPC returns `CircleMember` model. |
| 161712370 | BRO-5 | **Partial (fallback)** | `get_all_conversations_for_user` RPC missing on prod; fallback to `get_conversations_for_user` exists but migration `20261114020000_circles_conversations.sql` not deployed to prod. |
| 163640682 | BRO-13 | **Unfixed** | `JWT expired (PGRST303)` — no auto-refresh on 401 before RPC calls. |
| 164689844 | BRO-1D | **Unfixed** | `fetchConversationsWithCircles failed` — transient network/DNS. |
| 164469988 | BRO-1B | **Unfixed** | Audio format error (see above). |
| 164950281 | BRO-1F | **Unfixed** | YouTube init timeout (see above). |

---

## Action Items (Priority Order)

### P0 — New Critical Issues
1. **BRO-1H: "Call unavailable" guard** — In `lib/services/calls.dart:start()`, catch `PostgrestException` with code `42501` and surface user-friendly message ("Call unavailable", "User blocked", "Already in a call", etc.) instead of letting it crash to Sentry. The Supabase function raises 42501 for multiple distinct cases; client should handle gracefully.

2. **BRO-1G: Verify null-guard deployed** — Confirm release `1.6.3+38` includes commit `ecc5522` (added `_storageHeaders` null check in `supabase.dart`). Monitor Sentry for recurrence after deploy.

### P1 — Existing Unfixed Issues
3. **Guard `/call` route cast (BRO-1E/1A/12)** — Mirror `/chat` route pattern: `state.extra is Profile ? state.extra as Profile : null` and show error screen if null.

4. **Fix `watchMessages` stream re-listen (BRO-11)** — Make `watchMessages` return a broadcast stream that caches latest value and allows multiple listeners (like `watchConversations` fix in 4373172).

5. **Deploy conversation RPC migration (BRO-5)** — Apply `20261114020000_circles_conversations.sql` to production Supabase (creates `get_all_conversations_for_user`).

6. **Fix circle member cast (BRO-9)** — In `circle_detail_screen.dart`, map `CircleMember` → `Map<String,dynamic>` or change widget to accept model directly.

7. **Auth token refresh guard (BRO-13)** — Add `Supa.authStateChanges` listener that proactively refreshes session before expiry; wrap RPC calls with retry-on-401.

8. **Push deviceId race (BRO-Q)** — In `PushNotifications._refreshRegistration`, await `_deviceId` initialization or generate inline before RPC.

### P2 — Hardening
9. **YouTube player init retry (BRO-1F)** — In `bro_discover_screen.dart:_syncPlayer()`, wrap `YoutubePlayerController.fromVideoId` in retry with exponential backoff (max 2 retries, 2s/5s). Increase init timeout if package allows.

10. **Audio URL validation (BRO-1B)** — Before `AudioPlayer.setSource()`, validate URL scheme/format; catch `PlatformException` and show toast instead of crashing to Sentry.

11. **Monitor BRO-1G/1C recurrence** after `ecc5522` deploy: confirm `_storageHeaders` null guard eliminated the crash class.

---

## Notes

- **Fix campaign commits already in main (f9853d1):**
  - `ecc5522` (Dec 2): "resolve all 17 issues from deep code review" — added null guards, fixed `_storageHeaders`, RLS issues.
  - `4373172` (Dec 2): "fix sentry: circles stream leak and draft RLS" — `mounted` guards, stream subscription storage, `update().eq()` for drafts.
  - Uncommitted WIP in `lib/services/supabase.dart`, `ai_chat_controller.dart`, `main.dart`, `music_player_controller.dart`, `call_screen.dart` contains additional mitigations.

- **BRO-1H is the only brand-new error class** since last review. It stems from the new `call_sessions` RLS/functions (migration `20261120120000_call_sessions.sql`). The 42501 "Call unavailable" is intentional server-side validation; client needs to handle it gracefully.

- **BRO-1F and BRO-1B** are media playback issues (YouTube iframe, audio player) — non-fatal but noisy. Need defensive coding around external media sources.

- **BRO-1G** event predates the fix in `ecc5522`; should not recur in new releases.