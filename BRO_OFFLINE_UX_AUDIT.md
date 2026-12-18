# BRO Chat — Offline Behavior Audit

**Date**: December 17, 2026
**Scope**: What users see and can do when the device is offline — connectivity detection, banners, chat list, chat history, sending, media, calls, statuses, drafts

---

## Executive Summary

| Area | Offline Behavior | Quality |
|------|------------------|---------|
| Connectivity detection | `connectivity_plus` + HTTP probe, 3s debounce, 6s timeout | 🟡 Good but probe URL bug |
| Global banner | 44px "You're offline right now." in app scaffold | 🟢 Good |
| Chat list | **No local cache** → error state "Your chats didn't load" | 🔴 Gap |
| Chat history | **No local cache** → error state "Couldn't load this chat" (cold start) | 🔴 Gap |
| Sending text | ✅ Queued in SharedPreferences, auto-flush on reconnect, survives restart | 🟢 Excellent |
| Sending voice notes | ❌ Upload happens before queue → recording lost | 🔴 Gap |
| Sending attachments | ❌ Upload happens before queue → file lost | 🔴 Gap |
| Recent calls | 5-min secure-storage cache + offline note | 🟢 Good |
| Statuses | No cache → error state | 🟡 Gap |
| Drafts | Server-side only → lost on restart if unsent offline | 🟡 Gap |
| Scheduled messages | Server-side insert → fails offline, not queued | 🟡 Gap |
| Presence | You appear offline after 60s; peers see stale last-seen | 🟢 Acceptable |
| Read receipts / typing | No-op offline (expected) | 🟢 Expected |

**Core problem**: the app is server-first with **no local cache of conversations or messages**, and **media is uploaded before it is queued**, so media cannot be sent offline. Only text is durably queued.

---

## 1. Connectivity Detection — `lib/services/connection_monitor.dart`

```dart
static const Duration _debounceDuration = Duration(seconds: 3);
static const String _probeUrl = String.fromEnvironment('SUPABASE_URL',
    defaultValue: 'https://supabase.co');
static final ValueNotifier<bool> isOnline = ValueNotifier<bool>(true);
```

**Flow**:
1. Listens to `Connectivity().onConnectivityChanged` (wifi/mobile/ethernet).
2. Debounces 3s (avoids flapping on handover).
3. If no interface → `isOnline = false`.
4. If interface → HTTP GET `https://<SUPABASE_URL>/rest/v1/` with 6s timeout. **Any HTTP response (including 401) counts as reachable.**
5. Publishes `isOnline` ValueNotifier.

**Strengths**:
- Distinguishes "no interface" from "no internet" (airplane mode vs captive portal).
- 6s probe with 3s debounce avoids banner thrash.
- Accepts 401 as reachable (Supabase is up even if auth fails).

**Issues**:
| Issue | Detail | Impact |
|-------|--------|--------|
| **Wrong default probe host** | Defaults to `https://supabase.co/rest/v1/` unless `SUPABASE_URL` is passed via `--dart-define`. If not set, the app probes Supabase's root, not the user's project. A healthy supabase.co can mask a down project, and vice versa. | 🟡 False online/offline |
| Defaults to online | `isOnline` starts `true` before the first probe. On cold start in airplane mode there's a window (~probe time) showing online. | 🟢 Minor |
| No manual "retry" on banner | Banner is informational only; user must pull-to-refresh or retry actions. | 🟢 Acceptable |

---

## 2. Global Offline Banner — `lib/ui/states.dart:518-580`, mounted in `main.dart:722`

- 44px tall, `errorContainer` background, `onErrorContainer` text.
- `Icons.cloud_off` + "You're offline right now."
- Collapses with 250ms animation when online (`AnimatedSwitcher` with keys).
- `IgnorePointer(ignoring: online)` so it doesn't block touches when hidden.
- Lives in the app scaffold → appears on every screen (chats, chat, settings, calls, statuses).

**Verdict**: clear, global, non-blocking. Good. It does **not** say what you can/can't do offline, nor when you were last synced.

---

## 3. Chat List — `conversation_list_screen.dart`

- `late Stream<List<Conversation>> _conversations = Supa.watchConversations();`
- StreamBuilder:
  - `waiting && !hasData` → `ListSkeleton('Loading chats')`
  - `hasError` → `_ErrorState("Your chats didn't load", kLoadFailedDetail, onRetry: _reloadConversations)`
  - empty → "No chats yet" CTA
  - search no-match → "No chats match"

**Offline behavior**: `watchConversations()` calls `fetchConversations()` which fails offline → controller adds error → the list shows **"Your chats didn't load / We couldn't load this right now. Check your connection and try again. / Try again"**. Pull-to-refresh re-runs `_reloadConversations` → new stream → same error.

**There is no local cache of conversations.** (No `shared_preferences`/`sqflite`/drift key for conversations; the only persisted queues are the message outbox, calls cache, settings, drafts are server-side.)

**User experience**: cold start offline → error screen instead of their actual chat list. They cannot see who they chat with, last message previews, or unread counts. This is the biggest offline gap.

**Search offline**: `_searchError = kLoadFailedDetail` with a `cloud_off` inline error + Retry (line ~1271). Acceptable.

---

## 4. Chat History — `chat_screen.dart`

- `StreamBuilder<List<Message>>` on `Supa.watchMessages(conversationId)`.
- States:
  - `waiting && display.isEmpty` → `BubbleSkeleton`
  - `hasError` → `_ErrorState("Couldn't load this chat", kLoadFailedDetail, onRetry: setState)`
  - empty → `_EmptyState` with "Say hello" CTA
  - else → messages + pinned banner + composer

**There is no persistent message cache.** `_cachedMessages` is in-memory for the current session only. On cold start offline, the initial `.select()` in `watchMessages` fails → controller error → error state. The user cannot read past messages offline after an app restart.

**Risk (needs verification)**: `watchMessages` initializes the controller once per conversation (`_messageStreams.putIfAbsent`). The initial query runs in `onListen` when the first listener attaches. If the app was already showing a chat and the network drops, Supabase's postgres stream may error → `controller.addError` → the StreamBuilder swaps the visible message list for `_ErrorState`, **wiping the messages the user could already read**. If the stream merely stops emitting without error, the last data remains (stale but readable). The code does not distinguish "stream error" from "reconnect" and has **no periodic refetch for messages** (the conversation stream has a 60s poll; the message stream does not). On reconnect there is no explicit refetch of missed messages. **Recommend: refetch on connectivity-online and on stream re-subscribe, and treat stream errors as stale-data rather than a fatal error screen while cached data exists.**

**Pending message rendering**: `_displayMessages` merges server rows with in-flight pending rows, but **only includes pending with status `sending` or `failed`**. A message in status `queued` (e.g., restored from outbox on app start before flush, or set while the app was backgrounded mid-send) is **not rendered** in the conversation — it only appears in the outbox sheet. Minor inconsistency.

---

## 5. Sending Text — the one thing that works well

**Path** (`chat_screen.dart:_send`, `message_outbox.dart`, `pending_message.dart`):

1. User taps send → `_addPending(pending)` adds optimistic bubble (status `sending`) **and** persists to `MessageOutbox` (SharedPreferences key `bro.message_outbox.v1`).
2. `Supa.sendMessage(...)` is attempted.
3. On success → `_removePending` (removes from UI + outbox).
4. On failure → `_markPendingFailed` sets status `failed`, `retryCount++`, keeps it in outbox, snackbar: "That message didn't go through. It's still in the box if you want to retry."

**Outbox behavior**:
- Durable across app restarts (SharedPreferences). On load, any item still `sending` is reset to `queued` (process-restart safety).
- `_onConnectivityChanged` → when online → `_flushOutbox()` → `MessageOutbox.flush()` sends every `queued`/`failed` item in order, stops if the user signs out, removes on success, marks failed on error.
- `_restorePendingMessages()` on auth change/app start rehydrates and flushes if online.
- **Manual retry**: chat menu → "Message outbox" → per-item refresh button sets `queued` and flushes.
- **Expiry purge**: `flush()` removes items whose `expiresAt` is in the past. Note: text messages created via `_send` pass `expiry: _messageExpiry` which is **null** unless the conversation has disappearing messages enabled. So normal queued text has **no expiry and never auto-purges** — it will be sent whenever the user reconnects, however long offline. (There is an unused `PendingMessage.defaultExpiry()` = 24h that is not applied.)

**What the user sees**:
- Bubble shows spinner while `sending`.
- On failure: red error icon (`Icons.error_outline_rounded`) + snackbar.
- Outbox sheet lists items with "Waiting for connection" / "Waiting for retry" and a refresh button.
- On reconnect: messages flush automatically and bubbles update to sent/read.

**Verdict**: excellent for text. Durable, ordered, retryable, restart-safe.

**Issues**:
| Issue | Detail |
|-------|--------|
| Queued not shown in chat | `_displayMessages` excludes `queued`; only `sending`/`failed` render. A restored `queued` item is invisible in the conversation until flushed. |
| No expiry on normal queued text | `defaultExpiry()` unused; a message queued today may send weeks later. |
| Outbox in plaintext SharedPreferences | Message content sits unencrypted on disk. The app has app lock/secure screen; queued text should be encrypted (or at least this should be a known risk). |
| No cap/queue depth | Unbounded growth if offline long-term with many sends. |

---

## 6. Voice Notes — NOT offline-queueable

**Path** (`chat_screen.dart:_openVoiceNote`, `voice_note.dart:stopAndUpload`):

1. User records in `_VoiceNoteDialog` (local mic, works offline).
2. On stop → `VoiceNoteService.stopAndUpload()` → **uploads the m4a to Supabase storage immediately** (`Supa.uploadAttachment`).
3. Only after a successful upload does it build the `PendingMessage` (content = `voice:{path}`) and enqueue/attempt send.

**Offline behavior**: while offline, step 2 fails → `VoiceNoteOutcome.failed(uploadFailed)` → the dialog shows an error and the recording is **discarded** (temp file deleted in `finally`). The user cannot send the voice note later; they'd have to re-record. There is no outbox entry for the audio itself.

**Contrast**: text is queued after the optimistic add; voice notes queue only the *reference* after the media is already uploaded. Media-first ordering breaks offline queueing.

**Recommendation**: stage the audio locally (file/temp or secure storage) and enqueue a pending voice message with the local path; upload on flush, then send. Or at minimum, allow retry from the recording dialog before upload.

---

## 7. Attachments (photos/videos/docs) — NOT offline-queueable

**Path** (`chat_screen.dart:_sendAttachment`):

1. `_pickPhoto`/`_pickDocument` read bytes.
2. `Supa.uploadAttachment(conversationId, bytes, name, mime)` — **upload first**.
3. Then `Supa.sendMessage` with `attachment:{...}` content.
4. On any failure, if upload succeeded it deletes the orphan object.

**Offline behavior**: step 2 fails → snackbar "Couldn't send that file. Please try again." Nothing is queued; the user must re-pick the file. The bytes are held in memory only for the attempt.

**Same root cause as voice notes**: media is uploaded before enqueue, so offline send fails without a durable local copy.

**Recommendation**: persist the picked file locally (app documents/cache) and enqueue an pending attachment message; on flush, upload then send (and clean up orphans). This is the standard "outbox with media" pattern.

---

## 8. Recent Calls — good offline UX

`recent_calls_screen.dart` + `calls.dart`:

- `Calls.cached(owner)` reads `recent_calls_v2_<owner>` + timestamp from secure storage; **5-min TTL**, else returns empty.
- On init: shows cache immediately if non-empty, then `_load()`.
- `_load()` catches failure → `_unavailable = true`.
- UI: if `!online || _unavailable` → ListTile "You're offline" / "Couldn't sync recent calls", subtitle "Only history saved on this device is available.", trailing "Try again" button (disabled when offline).
- 12s refresh timer while visible; `_networkChanged` reloads on reconnect.

**Verdict**: cached history with an explicit offline explanation and retry. Good. (Note: cache TTL is 5 min, so after 5 min offline the list empties and only the "You're offline" tile shows — longer offline = no history.)

---

## 9. Statuses — `status_screen.dart`

- `StreamBuilder` on `Supa.watchStatuses()`.
- Error → `AppErrorState("Statuses didn't load", friendly, onRetry: token++)`.
- No local cache. Offline = error state with retry. Acceptable for a transient feed, but no last-known content.

---

## 10. Drafts — server-side only

- `Supa.loadDraft`/`saveDraft` read/write `conversation_participants.draft` (Supabase row).
- `_loadDraft()` in `initState`; typing updates the controller and a debounced save.
- **No local draft persistence.** If the user types offline and the app is killed/restarted, the draft is lost. Within a live session it survives (controller state), but not across restart or after the debounced save fails.

**Recommendation**: mirror drafts to local storage (encrypted) and flush to server on reconnect.

---

## 11. Scheduled Messages — server-side, not queued offline

`scheduled_messages.dart` inserts into Supabase for a server dispatcher. If offline, the insert fails; there is no local scheduled queue. Creating a schedule while offline will error (and no retry path). Acceptable but should be surfaced clearly.

---

## 12. Presence / Read Receipts / Typing

- **Presence** (`presence.dart`): 20s heartbeat `record_last_seen`, 12s poll of `visible_profiles`, 60s "online" window. When offline, `_ping` fails silently (debugPrint), so your own `last_seen` goes stale → after 60s peers see you offline. Peers' `last_seen` stays at the last known value → they show a stale "last seen X". Correct, expected behavior.
- **Read receipts**: `markRead` RPC fails offline; receipts won't update until reconnect. Expected.
- **Typing**: broadcast to a private channel; no-op offline. Expected.

---

## 13. Auth / Login

- `login_screen.dart`: before sign-in, if `!ConnectionMonitor.isOnline` and no custom hook → "You're offline. Check your connection and try again." Good.
- If a valid session exists, the app proceeds offline; Supabase auto-refresh may fail when the token expires, leading to auth errors. Chat screen handles auth changes by clearing/restoring pending and re-flushing. Outbox items are keyed by sender and persist, so they return on next login as the same user.

---

## 14. What the user sees — concrete scenarios

| Scenario | What they see |
|----------|--------------|
| Cold start, offline, open Chats | 44px banner + "Your chats didn't load" error + Try again (no list) |
| Cold start, offline, open a chat | 44px banner + "Couldn't load this chat" error + Try again (no history) |
| Online, send text, go offline before flush | Bubble spinner → red error + "still in the box"; outbox accessible; auto-sends on reconnect |
| Offline, send voice note | Recording works; on stop, upload fails → error in dialog, recording lost |
| Offline, pick a photo | Upload fails → "Couldn't send that file"; file lost |
| Open Recent Calls, offline | Cached 5 min (if fresh) with "You're offline / only history saved on this device"; after 5 min → "You're offline" tile only |
| Open Statuses, offline | "Statuses didn't load" + Retry |
| Type a draft offline, restart app | Draft lost (server-side only) |
| Schedule a message offline | Insert fails; no queue |

---

## 15. Recommendations (priority order)

### 🔴 P0 — core offline reading/ sending
1. **Encrypted local cache for conversations + messages** (the user's stated plan). Persist last-known conversation list (with last message, preview, unread, timestamps) and recent messages per conversation; render from cache immediately on cold start with an offline indicator, reconcile on reconnect. Encrypt at rest (e.g., encrypted DB or secure-storage-wrapped payload) given the app's lock/secure-screen posture.
2. **Offline media queue**: stage picked files / recorded audio locally and enqueue pending messages with local references; on flush, upload then send; clean up orphans. This makes voice notes and attachments offline-capable.

### 🟡 P1 — correctness and clarity
3. Fix `ConnectionMonitor` probe to use the project Supabase URL (not the `supabase.co` default) and surface "cannot reach server" distinctly from "no internet".
4. Refetch messages on reconnect / stream re-subscribe; do not show a fatal error screen when cached data exists — show stale data with an "offline · showing saved messages" state.
5. Render `queued` pending messages in the conversation (clock icon) so restored queue items are visible.
6. Add expiry/retention to queued text (e.g., 7 days) and a queue-depth cap; apply `defaultExpiry()` or an explicit policy.
7. Persist drafts locally and flush on reconnect.
8. Encrypt the outbox (or store queued content in an encrypted store) — it currently holds plaintext message text in SharedPreferences.
9. Add an "offline · last synced X" line in the chat header / chat list footer, and per-row "last updated" when the list is cached.

### 🟢 P2 — polish
10. Scheduled messages: queue locally and attempt on reconnect (or clearly disable scheduling while offline).
11. Statuses: cache last-known feed briefly.
12. Recent calls: extend cache TTL beyond 5 min (e.g., 24h) so longer offline sessions still show history.

---

## 16. Summary table

| Feature | Offline send/read | Durable across restart | Local cache | UX quality |
|---------|-------------------|------------------------|-------------|------------|
| Text send | ✅ queued + auto-flush | ✅ SharedPreferences | — | 🟢 |
| Text read | ❌ no cache | — | ❌ | 🔴 |
| Voice note send | ❌ lost on upload failure | ❌ | staging needed | 🔴 |
| Voice note read | ❌ signed URL per view, no cache | — | ❌ | 🔴 |
| Attachment send | ❌ lost on upload failure | ❌ | staging needed | 🔴 |
| Attachment read | ❌ no cache | — | ❌ | 🔴 |
| Chat list read | ❌ error state | — | ❌ | 🔴 |
| Recent calls | ✅ cached 5 min + note | ✅ secure storage | ✅ 5 min | 🟢 |
| Statuses read | ❌ error state | — | ❌ | 🟡 |
| Drafts | ⚠️ session only | ❌ server-only | ❌ | 🟡 |
| Scheduled messages | ❌ not queued | ❌ | ❌ | 🟡 |
| Presence | ✅ degrades to offline/stale | ✅ last_seen | ✅ in-memory | 🟢 |
| Outbox (text) | ✅ | ✅ plaintext prefs | — | 🟢 (encrypt) |

---

*Report generated by autonomous analysis. No code changes made.*