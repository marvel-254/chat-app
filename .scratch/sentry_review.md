# Sentry Production Issue Review — omix-systems/bro

**Date:** 2026-12-02  
**Scope:** All unresolved issues as of query (latest release `bro@1.6.2+37`)

---

## Summary Table

| Issue | Short ID | Title / Error | Count | Users | Severity | Root Cause Location | Status / Correlation |
|-------|----------|---------------|-------|-------|----------|---------------------|----------------------|
| 165070282 | **BRO-1G** | `Null check operator used on a null value` | 1+ | 1+ | **fatal** | `main.dart.js:8522` (minified frame) — likely `_storageHeaders` null `currentSession` throw in `Supa._storageHeaders` (supabase.dart:33-37) | **Fixed in WIP** — commit ecc5522 added null guard + throw; WASM load fix e3dde9f may also relate |
| 164629019 | **BRO-1C** | `Null check operator used on a null value` | 2 | 1 | **fatal** | `main.dart.js:59661` → likely same `_storageHeaders` / auth session null | **Fixed in WIP** — same as BRO-1G |
| 164765496 | **BRO-1E** | `GoError: There is nothing to pop` | 2 | 1 | **fatal** | GoRouter pop with empty stack — `/call/:conversationId` route pushes via `state.extra as Profile` (line 312) without guard; crash if deep-linked | **Unfixed** — unlike `/chat` route which guards `state.extra is Profile`, call route casts unconditionally |
| 164006556 | **BRO-1A** | `GoError: There is nothing to pop` | 7 | 1 | **fatal** | Same as BRO-1E | **Unfixed** |
| 163608771 | **BRO-11** | `Bad state: Stream has already been listened to` | 2 | 1 | **fatal** | `StreamController.broadcast` misuse — likely `watchConversations` or `Circles._watch` reusing single-subscription controller; multiple listeners on same stream | **Partial fix in 4373172** — circles_screen now stores/cancels subs; but `ConversationRealtime` and `watchMessages` still use single `broadcast` controller per conversation — can re-listen if widget rebuilds |
| 163624625 | **BRO-12** | `Instance of 'X' is not a subtype of 'Y'` | 5 | 2 | **fatal** | `main.dart:304` router callback — likely `state.extra as Profile` failing when `extra` is null or wrong type (call route, profile route) | **Unfixed** — same root as BRO-1E/1A |
| 161724417 | **BRO-8**  | `Null check operator used on a null value` | 366 | 5 | **fatal** | **circles_screen.dart:31** — `Circles.watchMyCircles()` callback fires after dispose; `mounted` check added in 4373172 but stream may emit before `mounted` flips | **Fixed in 4373172** (Nov 21) — `_circlesSub` stored, `mounted` guard, cancel in `dispose` |
| 161726837 | **BRO-9**  | `type 'CircleMember' is not a subtype of 'Map<String,dynamic>'` | 2 | 1 | **fatal** | **circle_detail_screen.dart ~449** — `_MembersList` casts row directly; RPC returns `CircleMember` model not map | **Unfixed** — `_mapCircleRow` returns `Circle`, but invite/member list uses raw RPC result |
| 162374859 | **BRO-N**  | `RLS violation: conversation_participants (42501)` | 21 | 0 | **error** | `saveDraft` used `upsert` on `conversation_participants`; RLS forbids insert | **Fixed in 4373172** — changed to `update().eq(...)` |
| 163640682 | **BRO-13** | `JWT expired (PGRST303)` | 5 | 1 | **error** | Supabase auth token expiry; no auto-refresh on 401; edge case when app backgrounded >1hr | **Unfixed** — need auth state listener to refresh before RPC calls |
| 162490627 | **BRO-X**  | `RLS violation conversation_participants (42501)` | 1 | 1 | **fatal** | Same as BRO-N — `saveDraft` upsert path | **Fixed in 4373172** |
| 161712370 | **BRO-5**  | `Function get_all_conversations_for_user not found (PGRST202)` | 29 | 2 | **fatal** | **supabase.dart:1109** — enhanced RPC missing on prod; fallback to `get_conversations_for_user` exists but may also be missing | **Partial** — fallback logic in place (line 1119-1138), but migration `20261114020000_circles_conversations.sql` not deployed to prod |
| 164689844 | **BRO-1D** | `fetchConversationsWithCircles failed: ClientException` | 2 | 1 | **error** | Network/DNS or RPC timeout — same call as BRO-5 | **Unfixed** — transient network |
| 164469988 | **BRO-1B** | `PlatformException WebAudioError: MEDIA_ELEMENT_ERROR: Format error (Code: 4)` | 11 | 0 | **error** | **chat_screen.dart:2547** `_player = AudioPlayer()` + `setSource` with bad URL / unsupported format | **Unfixed** — need URL validation / fallback |
| 164950281 | **BRO-1F** | `YouTube player failed to initialize within 30 seconds` | 2 | 0 | **error** | `bro_music_screen` / `bro_discover_screen` YouTube iframe init timeout | **Unfixed** — need longer timeout or retry |
| 162420322 | **BRO-Q**  | `You need to specify the deviceId` | ? | ? | **error** | **push_notifications.dart:228** — `_deviceId` null when calling `register_bro_push` | **Unfixed** — race: `_deviceId` read from storage not ready before RPC |

---

## Action Items (Priority Order)

1. **P0 — Guard `/call` route cast** (BRO-1E/1A/12): Mirror `/chat` pattern — `state.extra is Profile ? state.extra as Profile : null` and show error screen if null.

2. **P0 — Fix `watchMessages` stream re-listen** (BRO-11): Make `watchMessages` return a `broadcast` stream that caches latest value and allows multiple listeners (like `watchConversations` fix), or ensure single subscription per conversation lifecycle.

3. **P0 — Deploy conversation RPC migrations** (BRO-5): Ensure `20261114020000_circles_conversations.sql` (creates `get_all_conversations_for_user`) is applied to production Supabase.

4. **P1 — Fix circle member cast** (BRO-9): In `circle_detail_screen.dart`, map `CircleMember` → `Map<String,dynamic>` or change widget to accept model directly.

5. **P1 — Auth token refresh guard** (BRO-13): Add `Supa.authStateChanges` listener that proactively refreshes session before expiry; wrap RPC calls with retry-on-401.

6. **P1 — Push deviceId race** (BRO-Q): In `PushNotifications._refreshRegistration`, await `_deviceId` initialization or generate inline before RPC.

7. **P2 — Audio/YouTube hardening** (BRO-1B/1F): Validate stream URLs before `setSource`; increase YouTube init timeout; add exponential backoff retry.

8. **P2 — Monitor BRO-1G/1C recurrence** after `ecc5522` deploy: confirm `_storageHeaders` null guard eliminated the crash class.

---

## Notes

- The fix campaign **commit ecc5522** ("resolve all 17 issues from deep code review") and **commit 4373172** ("fix sentry: circles stream leak and draft RLS") have already addressed BRO-8, BRO-N, BRO-X, and the `_storageHeaders` null-deref class (BRO-1G/1C/8/Z/J/R/P/H/G/E/B/7/6/4).
- Uncommitted WIP in `lib/services/supabase.dart`, `ai_chat_controller.dart`, `main.dart`, `music_player_controller.dart`, `call_screen.dart` contains the mitigations for the above.
- BRO-H (282 events, 1 user) shows minified `/app/` stack only — needs symbolicated stack or newer event to classify.
- BRO-4/6/7 are ancient (Nov 17, old releases `1.2.x`) — likely fixed by subsequent Flutter/SDK upgrades.