# BRO Notification System — Design & Build Plan (v3)

## Branch
`feat/notification-system-v3`, branched from `main` (39109c6).
Worktree: `.worktrees/notifications-v3`.

## Code review findings (verified against main)

### Current architecture
**Delivery (L1):** FCM HTTP v1 via Edge Function `push-new-message` (Deno), driven by
`claim_bro_push()` on `bro_push_deliveries` (lease, 5 retries, backoff 30s→15min→1hr),
triggered by DB triggers on `messages`/`call_sessions` inserting into `bro_push_events`
(1h TTL). Platform picks FCM native (android/iOS) vs Web Push (VAPID/Firebase JS).
Payloads are **generic** — never include message text or sender name (enforced by tests).

**Intelligence (L2):** `bro_notification_preferences` has only `messages`, `calls`,
and (added 20261219000002) `muted_conversations` jsonb with a `@mention`-in-muted
override in `bro_eligible_push`. No categories, priorities, grouping, quiet hours,
sound/vibration, previews, or dedup.

**Center (L3):** There is **no in-app notification history**. `bro_push_deliveries` is a
transient delivery queue with TTL/retention — it is NOT a notification archive and must
not be repurposed as one.

### Gaps vs. the requested design
1. No persistent notification-event model (activity history) separate from push delivery.
2. No notification categories / prioritization / grouping / dedup / quiet hours / sound+ vibration.
3. No per-conversation controls beyond mute (mute exists; no per-chat preview/sound/priority).
4. No Android per-category channels (only `bro_messages`/`bro_calls`; no per-chat per-policy).
5. No notification center UI, badge counts, quick actions (reply/mark-read), history nav.
6. Web push: background message → generic notification, no action buttons, no badge count source.
7. No "suppress when viewing conversation" (client) or "defer in quiet hours" (server) logic.

### Key constraints respected
- Keep generic push payload approach where possible; **never put message content into
  push queues/DB events** (privacy). Persistent history lives in the client from data the
  client already has (encrypted in-app messages), not from push payloads.
- Deterministic, user-controlled "smart" priority — **not an AI**.

## Proposed three-layer architecture

### Layer 1 — Delivery (unchanged transport, richer payload)
- Reuse `bro_push_events` / `bro_push_deliveries` / `claim_bro_push` as the push queue.
- Extend `delivery.ts` payload to carry **routing hints only** (no content): category,
  conversation id, event id, priority hint, per-category Android channel, collapse id,
  actions metadata. Keep `message`/`call` generic body. Add web action buttons + badge count hint.
- Retention unchanged (1h events, 5 retries). No sensitive content ever in push.

### Layer 2 — Notification intelligence (server logic + shared Dart policy)
New tables + RPC (migration):
- `bro_notification_events` — **persistent notification-event model** (activity history).
  Stores non-sensitive metadata only (type, conversation ref, actor id, created_at, read/dismissed
  state). Content text stays in `messages` (already encrypted/readable in-app).
  - Written by the app when a notification is *handled*, and by a DB/trigger path for history
    completeness. Decoupled from `bro_push_deliveries` (push queue may expire; history persists).
- `bro_notification_preferences` extended: sound/vibration per category, quiet hours
  (start/end/timezone/days/exceptions), previews on/off per category/conversation,
  priority (urgent/normal), per-conversation overrides (mute exists; add sound/preview/priority).
- `bro_notification_state` — dedup/grouping windows, per-user counters.
- New RPCs: `upsert_notification_event`, `list_notification_events` (history), `set_quiet_hours`,
  `set_conversation_preference`, `compute_delivery_priority` (deterministic), `claim_delivery_batch`.
- Deterministic priority rules (server-side SQL/function + mirrored Dart):
  - DMs from favourite/close-friend contacts > mentions > DMs > group announcements >
    group messages > reactions > social activity.
  - Mentions in a muted conversation still notify (existing override generalized).
  - Repeated reactions to the same message within a window are consolidated (one event).
  - Calls bypass quiet hours (urgent/interruption).
  - All rules expressed as explicit, user-overridable config — no ML.

### Layer 3 — Notification center, badges, quick actions, history, navigation
- New Flutter package/feature:
  - `NotificationCenter` (in-app list/history, persistent, read/unread, dismiss,
    grouped-by-time, deep-link to conversation/call/recent-calls).
  - `NotificationPreferencesScreen` (rewritten/extending existing settings screen): categories,
    sound, vibration, quiet hours, previews per conversation, mute with duration picker.
  - Per-conversation "notification controls" (mute/sound/previews/priority) reachable from chat list long-press and chat header.
  - Badges: app icon badge (Android/iOS) + in-app unread counts (reuse conversation unread).
  - Quick actions: reply (Android InlineReply via flutter_local_notifications + RemoteInput; web via action),
    mark read.
  - Suppression: when the user is already viewing the conversation (client checks current route
    + unread==0), suppress the foreground SnackBar/notification and only record in history.
  - Navigation: center items deep-link via existing `PushNavigation`/router; history → conversation.

### Smart notification (deterministic, user-controlled)
Priority policy is explicit data + rules (not AI). Surprise/favourite contacts,
mention detection (existing `muted_conversations` mention query generalized), reaction
consolidation via time window, and quiet-hours deferral (queue until window ends for
non-urgent; bypass for calls). All user-configurable and documented.

## Files to touch (proposed)
- `supabase/migrations/20261230000000_notification_system_v3.sql` — events table, prefs extensions,
  RPCs, views, triggers (history + priority + dedup + quiet hours).
- `supabase/functions/push-new-message/delivery.ts` + test — richer routing hints/category/channel/actions.
- `lib/services/notification_preferences.dart` (new) — prefs model + persistence.
- `lib/services/notification_events.dart` (new) — persistent event client (history).
- `lib/services/notification_policy.dart` (new) — deterministic priority/suppression/dedup logic (pure, testable).
- `lib/services/notification_channels.dart` (new, adopted from Phase 2) — per-category/per-conversation channels.
- `lib/services/notification_center.dart` + `lib/screens/notifications/notification_center_screen.dart` (new).
- `lib/screens/settings/notification_settings_screen.dart` (rewritten, category prefs).
- `lib/main.dart` / `lib/routes/settings_routes.dart` — wire center route + channels init.
- `lib/services/push_notifications.dart` — foreground suppression, center record, badge refresh.
- `web/service-worker.js` — action buttons, badge count hint, click routing.
- Tests: `test/notification_policy_test.dart`, `test/notification_events_test.dart`, etc.

## Verification gates (per repo AGENTS.md)
`flutter analyze`, `flutter test`, `./scripts/build.sh web`, plus Deno tests for delivery.ts.
DB migration marked "applied on prod gate" separately (deploy gate may be off).

## Open decisions for you
1. Persistent history: client-side (from already-readable messages, no new server content)
   vs. a server-side `bro_notification_events` metadata table. I recommend **server metadata
   table + client hydration**, so history survives uninstalls/reinstalls where data allows and
   supports cross-device dismissal — while still never storing message plaintext.
2. Web action buttons: native notification actions are limited on web; propose "Open" + "Mark read"
   via notificationclick.
3. Scope of v3: full center + prefs + deterministic policy now; richer Android InlineReply and
   iOS UNNotificationService extension as a follow-up if desired.
