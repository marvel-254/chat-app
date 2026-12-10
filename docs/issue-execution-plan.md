# BRO Issue Execution Plan — Bugs + P1 + P2 Core Chat (14 issues)

**Generated:** 2026-12-05  
**Base branch:** `main` (opencode-final, after current session)  
**Work branch:** `feat/bro-issue-sprint` (single branch, issues in order)  
**Verification:** local `flutter analyze --no-fatal-infos` + `flutter test` per issue; full CI gate at end

---

## Priority Order

| # | Issue | Title | Type | Verification gate |
|---|-------|-------|------|-------------------|
| 1 | **#225** | Diagnose and verify Android message push delivery end to end | P1 bug | Local: wiring + FCM token registration; Device: real delivery |
| 2 | **#229** | Configure and verify production web push notifications | P1 bug | Local: `push-config.js` injection, service worker; Device: browser push |
| 3 | **#179** | Prevent the callee from missing the initial WebRTC offer | P1 | Local: state machine + call-turn; Device: cross-network call |
| 4 | **#181** | Create friendship-timeline rows through owner-stamping RPCs | P1 | Local: migration + RPC + client call; Staging: DB |
| 5 | **#180** | Make incoming-call delivery reliable outside the foreground | P2 | Local: notification channel + push handler; Device: background call |
| 6 | **#186** | Verify TURN availability and expose ICE setup failures | P2 | Local: call-turn secret config + ICE logging; Device: relay test |
| 7 | **#230** | Record and send voice notes from web chat | P2 | Local: MediaRecorder + voice_note_send; Browser: record→send |
| 8 | **#176** | Support video and voice statuses | P2 | Local: status composer + media picker + upload; Device: view |
| 9 | **#228** | Add polls to conversations | P2 | Local: poll model + composer + vote RPC + UI |
| 10 | **#227** | Add in-chat search for messages | P2 | Local: search RPC + index + UI + debounce |
| 11 | **#226** | Support forwarding messages between chats | P2 | Local: forward RPC + message copy + UI |
| 12 | **#183** | Define and enforce the follow-privacy model | P2 | Local: private-account flow + approve/remove + audience |
| 13 | **#182** | Align friendship-date visibility with shared timeline contract | P2 | Local: migration fix + RPC read + UI |
| 14 | **#215** | Validate Bestie accessibility and small-screen response handling | P2 (a11y) | Local: a11y audit + responsive test + screen reader |

---

## Issue-by-Issue Technical Plan

### 1. #225 — Android push delivery end-to-end

**Root cause hypothesis:** FCM registration token not reaching server, or `push-new-message` Edge Function not delivering, or token invalid/UNREGISTERED.

**Files to inspect:**
- `lib/services/push_notifications.dart` — `registerPush()`, token flow
- `lib/services/push_message_target.dart` — `PushMessageTarget` selection
- `supabase/functions/push-new-message/` — Edge Function delivery logic
- `android/app/src/main/kotlin/.../MainActivity.kt` — notification channel (already in stash)
- `android/app/build.gradle.kts` — Firebase plugin + `google-services.json`

**Steps:**
1. Add verbose logging to `registerPush()` → confirm token reaches `bro_push_devices`
2. Verify `bro_queue_push` → `bro_push_events` → `claim_bro_push` pipeline
3. Check `push-new-message` logs in Supabase dashboard for failures
4. Ensure `bro_calls` notification channel exists (from stash: `MainActivity.kt` lines 16–40)
5. Test: send message from second account → verify delivery on device

**Verification:** Real device receives notification when app is backgrounded/killed.

---

### 2. #229 — Production web push config

**Current state:** `https://bro.omixsystems.store/app/push-config.js` returns `BRO_FIREBASE_CONFIG = null`

**Root cause:** GitHub Pages workflow doesn't inject `FIREBASE_WEB_*` vars into the build.

**Files:**
- `.github/workflows/pages.yml` — needs `FIREBASE_WEB_APP_ID`, `FIREBASE_WEB_SENDER_ID`, `FIREBASE_WEB_PROJECT_ID`, `FIREBASE_WEB_VAPID_KEY` as build env
- `scripts/vercel-build.sh` / `scripts/build.sh` — must accept `--dart-define` for web push keys
- `web/index.html` — loads `push-config.js`
- `web/service-worker.js` — FCM web compat (already exists)

**Steps:**
1. Add the 4 `FIREBASE_WEB_*` vars to GitHub repo **Variables** (not secrets — they're client-safe)
2. Update `pages.yml` to pass them as `--dart-define` to `flutter build web`
3. Ensure `scripts/build.sh web` forwards `--dart-define` to the flutter command
4. Rebuild web → verify `push-config.js` contains real config
5. Test: register for push in browser → send message → verify notification

**Verification:** Browser receives push when tab is closed/backgrounded.

---

### 3. #179 — Callee misses initial WebRTC offer

**Root cause (from issue):** Callee transitions session to `accepted` before peer setup + subscription to `bro-call:<callId>` finish. Caller polls status and sends offer while callee isn't listening.

**Files:**
- `lib/screens/call_screen.dart` — callee accept flow
- `lib/services/calls.dart` — session state transitions
- `lib/services/call_state_machine.dart` — state machine
- `supabase/functions/call-turn/` — TURN credentials (needs secrets)

**Steps:**
1. In `call_screen.dart`: move `accepted` transition to **after** `peerConnection.setRemoteDescription(offer)` + `peerConnection.setLocalDescription(answer)` + Realtime subscription confirmed
2. Add `await` on subscription `stream.first` before marking accepted
3. Optionally: caller should retry offer on ICE `failed`/`disconnected` (defensive)
4. Verify `CallIce.configuration` timeout ≥ 10s (stash notes 10s already)

**Verification:** Cross-network Android↔Web call connects reliably; no "missed offer" in logs.

---

### 4. #181 — Friendship-timeline owner-stamping RPCs

**Root cause:** `addPhoto`/`addDate` write without `owner_id`; migration requires it and RLS enforces `owner_id = auth.uid()`.

**Files:**
- `lib/services/friendship_timeline.dart` — `addPhoto`, `addDate`
- `supabase/migrations/20261118120000_friendship_timeline.sql` — RPCs `add_friendship_photo`, `add_friendship_date`
- `lib/screens/profile/` — UI calling these

**Steps:**
1. Verify RPCs exist in linked DB: `supabase db query --linked "select * from pg_proc where proname like 'add_friendship_%'"`
2. Update `FriendshipTimelineService.addPhoto`/`addDate` to call RPCs instead of direct insert
3. Add migration if RPCs missing (unlikely — HANDOFF says they exist)
4. Test: add photo/date → verify row has `owner_id = current_user`

**Verification:** `flutter test` + manual add in app → DB row has correct `owner_id`.

---

### 5. #180 — Incoming-call reliability outside foreground

**Root cause:** Current call push is a regular alert; no full-screen/foreground call UI; background/terminated delivery untested.

**Files:**
- `lib/main.dart` — incoming call orchestration, push handling
- `lib/services/push_notifications.dart` — `onMessageOpenedApp`, `getInitialMessage`
- `android/app/src/main/kotlin/.../MainActivity.kt` — `bro_calls` channel (stash lines 16–40)
- `supabase/functions/push-new-message/` — call push payload

**Steps:**
1. Ensure `bro_calls` notification channel is HIGH importance with ringtone (from stash)
2. In `push-notifications.dart`: handle `data.type == 'call'` → navigate to `CallScreen` with `callId`
3. In `main.dart`: on cold start, check `getInitialMessage()` for call → launch `CallScreen`
4. Ensure `CallScreen` can be launched without prior navigation context
5. Test: kill app → call from second device → verify full-screen incoming UI rings

**Verification:** Device receives full-screen call UI when app is backgrounded and killed.

---

### 6. #186 — Verify TURN availability + expose ICE failures

**Root cause:** `call-turn` returns 503 (no secrets) → falls back to STUN only. No client-side visibility into ICE failure.

**Files:**
- `lib/services/call_ice.dart` — `CallIce.configuration()`, TURN fetch
- `supabase/functions/call-turn/index.ts` — Edge Function (deployed, needs secrets)
- `docs/CALLS.md` — updated in stash with Cloudflare TURN config
- `lib/screens/call_screen.dart` — ICE state handling

**Steps:**
1. Provision Cloudflare Realtime TURN: create TURN key → set `CLOUDFLARE_TURN_KEY_ID`, `CLOUDFLARE_TURN_API_TOKEN` in Supabase secrets
2. Deploy `call-turn` function (already v1 active)
3. In `CallIce.configuration`: on 503, log warning + set `iceServers` to STUN only; expose `turnUnavailable` flag
4. In `CallScreen` / `CallStateMachine`: surface `turnUnavailable` as "Relay unavailable — calls may fail on restricted networks" banner
5. Add ICE connection state logging: `checking` → `connected`/`failed`/`disconnected`
6. Test: two devices on different NATs (e.g., mobile + WiFi) → verify TURN relay used

**Verification:** `call-turn` returns 200 with `turn:`/`turns:` URLs; cross-NAT call connects.

---

### 7. #230 — Record and send voice notes from web chat

**Current state:** Web composer exits instead of recording; Android has `voice_note_send.dart` flow.

**Files:**
- `lib/services/voice_note_send.dart` — native recording (Android)
- `lib/services/voice_note.dart` — codec/playback
- `lib/screens/chat/chat_screen.dart` — composer mic button
- `web/index.html` — needs HTTPS for `MediaRecorder` (Pages is HTTPS)
- `lib/screens/chat/widgets/` — attachment sheet (voice note button)

**Steps:**
1. In `ChatScreen` / composer: detect `kIsWeb` → show web voice note button
2. Implement `WebVoiceNoteRecorder` using `MediaRecorder` API via `dart:js_interop` or `package:record` web support
3. Record → `Blob` → convert to base64/Uint8List → upload via `Supa.uploadVoiceNote` (reuse existing upload)
4. Send as message with `type: 'voice_note'`, `voice_note_url`, `duration`
5. Reuse `VoiceNotePlayer` widget for playback (already exists)
6. Enforce max duration (e.g., 2 min) with timer UI

**Verification:** Web app: hold mic → record → send → recipient plays on web + Android.

---

### 8. #176 — Video and voice statuses

**Current state:** Status supports text, photos, mood. Video/voice are gaps.

**Files:**
- `lib/screens/status_composer.dart` — create flow
- `lib/screens/status_viewer.dart` — viewer (already has motion-aware, insights)
- `lib/services/status_feed.dart` — feed + upload
- `lib/services/supabase.dart` — `createStatus`, `watchStatuses`
- `supabase/migrations/20261102000000_chat_media_calls.sql` — status buckets

**Steps:**
1. Extend `StatusComposer`: add video (camera/gallery) and voice (record) tabs
2. Video: reuse `image_picker` → upload to `status-media` bucket (or chat-media) → store `video_url`, `duration`, `type: 'video'`
3. Voice: reuse web/Android voice note recorder → upload → `voice_url`, `duration`, `type: 'voice'`
4. `StatusViewer`: handle `type: 'video'` → `VideoPlayer`; `type: 'voice'` → `VoiceNotePlayer`
5. Update `StatusFeed` to render thumbnails for video, waveform for voice
6. Ensure 24h TTL + cleanup works for new types

**Verification:** Create video/voice status → appears in feed → plays correctly on viewer.

---

### 9. #228 — Add polls to conversations

**Scope:** Authorized member creates poll → others vote → results visible.

**Files:**
- `lib/screens/chat/chat_screen.dart` — composer + message list
- `lib/services/supabase.dart` — new RPCs
- `supabase/migrations/` — new migration for `polls` + `poll_options` + `poll_votes` tables
- `lib/screens/chat/widgets/` — `PollComposer`, `PollBubble`, `PollResults`

**Steps:**
1. Migration: `polls(id, conversation_id, creator_id, question, allows_multiple, expires_at)`, `poll_options(id, poll_id, text, position)`, `poll_votes(poll_id, option_id, user_id, created_at)` + RLS
2. RPCs: `create_poll(conversation_id, question, options[], allows_multiple)`, `vote_poll(poll_id, option_id)`, `get_poll_results(poll_id)`
3. Composer: "Poll" action in attachment sheet → `PollComposer` modal
4. Bubble: render question + options + vote buttons (if not voted) or results bars (if voted)
5. Real-time: subscribe to `poll_votes` for live updates
6. Enforce: only conversation participants can create/vote; one vote per user per option (or multiple if allowed)

**Verification:** Create poll → vote from second account → results update in real time.

---

### 10. #227 — In-chat search for messages

**Scope:** Search messages within a conversation with pagination.

**Files:**
- `lib/screens/chat/chat_screen.dart` — search UI (app bar action)
- `lib/services/supabase.dart` — `searchMessages(conversationId, query, limit, offset)`
- `supabase/migrations/` — add `tsvector` column + GIN index on `messages.content` + trigger
- `lib/screens/chat/widgets/` — `SearchResultsList`, `SearchResultTile`

**Steps:**
1. Migration: `ALTER TABLE messages ADD COLUMN content_tsv tsvector GENERATED ALWAYS AS (to_tsvector('english', content)) STORED; CREATE INDEX messages_content_tsv_idx ON messages USING GIN (content_tsv);`
2. RPC: `search_messages(p_conversation_id, p_query, p_limit, p_offset)` using `content_tsv @@ plainto_tsquery('english', p_query)`
3. Client: search icon in chat app bar → search field → debounced RPC calls → results list with highlight
4. Tap result → scroll to message (highlight briefly)
5. Empty state + "no results" + loading skeleton

**Verification:** Search "hello" → returns matching messages → tap jumps to message.

---

### 11. #226 — Forward messages between chats

**Scope:** Select message(s) → forward → pick conversation(s) → send copies.

**Files:**
- `lib/screens/chat/chat_screen.dart` — message long-press → forward action
- `lib/services/supabase.dart` — `forwardMessage(messageId, targetConversationId)` RPC
- `lib/screens/chat/widgets/` — `ForwardSheet` (conversation picker)

**Steps:**
1. RPC: `forward_message(p_message_id, p_target_conversation_id)` → inserts new message with same content/type/media, `forwarded_from` = original message id, `forwarded_at` = now
2. UI: long-press message → "Forward" → `ForwardSheet` shows recent conversations (reuse `ConversationList` logic)
3. Multi-select: checkbox mode in `ForwardSheet` → forward to multiple
4. Preserve: media URLs, voice notes, reply context (optional), poll (recreate?)
5. Sent message shows "Forwarded" label + original sender name

**Verification:** Forward text/image/voice → appears in target chat with "Forwarded" badge.

---

### 12. #183 — Define and enforce follow-privacy model

**Current state:** Follows are public, immediate, no approval. But "Followers" status audience exists — new follow may grant access unintentionally.

**Files:**
- `lib/services/supabase.dart` — `isFollowing`, `setFollowing`, `getFollowers`, `getFollowing`
- `supabase/migrations/` — `user_follows` table, RLS
- `lib/screens/profile/` — profile view, follow button
- `lib/screens/settings/` — privacy settings

**Steps:**
1. Add `profiles.is_private` column (default false)
2. If `is_private`: `setFollowing` inserts into `follow_requests` (pending) instead of `user_follows`
3. Target user sees "Follow requests" → approve/deny → moves to `user_follows` or deletes
4. "Remove follower" action for public accounts
5. Status audience "Followers" → only approved followers (not pending)
6. UI: private account badge on profile; follow button shows "Requested" state
7. Migration: backfill `is_private = false` for existing users

**Verification:** Private account → follow request → approve → appears in followers; status audience "Followers" respects approval.

---

### 13. #182 — Align friendship-date visibility with shared timeline contract

**Root cause:** `friendship_timeline_for_peer` returns dates only when `owner_id = current_user`; but UI says "both friends keep together" and "disappears for both."

**Files:**
- `supabase/migrations/20261118120000_friendship_timeline.sql` — `friendship_timeline_for_peer` RPC
- `lib/services/friendship_timeline.dart` — client calls
- `lib/screens/settings/friendship_timeline_screen.dart` — UI

**Steps:**
1. Fix RPC: `friendship_timeline_for_peer(p_peer_id)` should return rows where `owner_id IN (auth.uid(), p_peer_id)` and `peer_id = p_peer_id` (both directions)
2. Add `owner_id` to SELECT so UI knows who added it
3. "Delete for both" RPC: `delete_friendship_date(p_date_id)` → deletes row regardless of owner (both can delete)
4. UI: show owner avatar badge on each date; long-press → "Remove for both"

**Verification:** User A adds date → User B sees it → User B deletes → gone for both.

---

### 14. #215 — Bestie accessibility + small-screen response handling

**Scope:** Audit chat UI for a11y (screen readers, large text, narrow layouts) and fix.

**Files:**
- `lib/screens/chat/chat_screen.dart` — message list, composer
- `lib/screens/chat/widgets/` — bubbles, `AiChatScreen`, `Bestie` responses
- `lib/ui/states.dart` — shared states (must have semantics)
- `lib/theme/app_colors.dart` — contrast ratios

**Steps:**
1. Run `flutter test` with `flutter_test` a11y matchers (add `test/a11y_test.dart`)
2. Semantics: every interactive element has label; `Bestie` response has "AI response" role
3. Large text: wrap all text in `MediaQuery.of(context).textScaler` safe layouts; no overflow
4. Narrow layout (< 400dp): composer stacks vertically; bubbles wrap; no horizontal overflow
5. Screen reader: `Semantics(label: ..., child: ...)` on bubbles, actions (copy, retry, regenerate)
6. Focus order: Tab navigates conversation list → chat → composer → send
7. Reduced motion: respect `MediaQuery.of(context).disableAnimations`
8. Color contrast: verify all text ≥ 4.5:1 against dark background (app_colors.P)

**Verification:** `flutter test` a11y suite passes; manual test with TalkBack/VoiceOver on device.

---

## Migration & Secrets Checklist

| Item | Needed for | Status |
|------|------------|--------|
| `FIREBASE_WEB_*` GitHub Variables | #229 | ❌ Add to repo vars |
| Cloudflare TURN key + `CLOUDFLARE_TURN_KEY_ID`, `CLOUDFLARE_TURN_API_TOKEN` Supabase secrets | #179, #180, #186 | ❌ Provision + set |
| `profiles.is_private` column + `follow_requests` table | #183 | ❌ New migration |
| `messages.content_tsv` + GIN index | #227 | ❌ New migration |
| `polls` / `poll_options` / `poll_votes` tables | #228 | ❌ New migration |
| `friendship_timeline` RPC fix | #182 | ❌ Migration (RPC replace) |
| `bro_calls` notification channel (Android) | #180, #225 | ✅ In stash, cherry-pick |

---

## Workflow Per Issue

```bash
# 1. Start from clean main (after opencode)
git checkout main && git pull origin main

# 2. Create work branch once
git checkout -b feat/bro-issue-sprint

# 3. For each issue in order:
#    a. Implement (cherry-pick from stash where relevant)
#    b. Add/adjust tests
#    c. flutter analyze --no-fatal-infos  (must be 0)
#    d. flutter test --no-pub --concurrency=4  (all pass)
#    e. Commit with conventional message: "fix(issue): ... (#225)"
#    f. gh issue close <num> --comment "Implemented in <commit>"

# 4. After all 14:
#    a. Full regression: flutter analyze --no-fatal-infos && flutter test
#    b. Local web build: flutter build web --release --dart-define=...
#    c. Bump version in pubspec.yaml
#    d. Commit version bump
#    e. git push origin main vX.Y.Z  (triggers CI + APK build + release)
#    f. Verify CI green + release assets + Pages deploy
```

---

## Risks & Mitigations

| Risk | Mitigation |
|------|------------|
| Opencode pushes to `main` mid-sprint | Rebase `feat/bro-issue-sprint` onto `main` daily; resolve conflicts by taking main's authoritative files (per skill) |
| Local Android SDK incomplete | Use CI APK build as artifact authority; don't block on local `flutter build apk` |
| Device-side verification needed for #225, #229, #179, #180, #186 | Mark issues "code-complete + locally verified"; you sign off device tests at end |
| E2EE half-work in stash conflicts with normal chat | **Never** cherry-pick E2EE files (`signal_e2ee.dart`, E2EE migrations, disabled send paths) — they're explicitly not ready |
| Secrets rotation | Never log/commit secrets; set directly in Supabase/GitHub UI |

---

## Next Steps

1. **Wait for opencode to idle** (no commits for 10+ min, or you confirm done)
2. **Draw branch** `feat/bro-issue-sprint` from final `main`
3. **Start #225** — Android push wiring (cherry-pick `MainActivity.kt` notification channel from stash)
4. Proceed sequentially through the 14 issues