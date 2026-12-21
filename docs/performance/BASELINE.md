# BRO — Performance Engineering: Baseline & Findings

Status: **Phase 1 baseline (static + static-analysis), before optimization**
Branch: `perf/performance-engineering`
Base commit: `a5306bc` (main)
Date: 2026-12-21

> Rule from the brief: no invented measurements. Where a number is not
> instrumented here, it is marked **static finding** (code-level evidence)
> rather than a fabricated timing. Device timings require a physical device /
> profile build and are tracked in `MEASUREMENTS.md` once tooling is available.

## 1. Scope & method

- Worktree: `/tmp/opencode/bro-perf-worktree` (isolated from shared `main` tree,
  per `AGENTS.md`).
- Flutter 3.47.9 / Dart 3.13.7, channel stable.
- `flutter pub get` clean; `flutter analyze` -> **No issues found** (baseline).
- `flutter test` suite is the regression gate for every stage.
- Static review of the hot paths named in the brief: chat list, message list,
  presence, media images, navigation shell.

## 2. Repository shape (context for blast radius)

- 170 Dart files under `lib/`, ~52.8k lines.
- `lib/screens/chat/chat_screen.dart` is **8,461 lines** — the single largest
  and highest-frequency file (message list, reactions, voice notes, polls).
- `lib/screens/chat/conversation_list_screen.dart` is **~1,380+ lines**.
- `lib/services/supabase.dart` is **2,597 lines** (all data access + streams).
- Build/release config exists for Android, iOS, web, Windows, Linux, macOS.

## 3. Concrete bottlenecks identified (code evidence)

### 3.1 Global presence fan-out — `lib/services/presence.dart`
- `Presence.epoch` is a single global `ValueNotifier<int>` incremented on every
  presence refresh.
- Refreshes are driven by: a **12 s polling timer** (`_ensurePoll`), the realtime
  `profiles` channel (`_reloadWatchedGames`), and `setListPeers`/`focus` changes.
- Every presence-dependent widget subscribes via `ValueListenableBuilder<int>`:
  - `conversation_list_screen.dart` (list rows via `Presence.epoch`),
  - `chat_screen.dart` header + status line (lines ~2419, ~3110),
  - `user_profile_screen.dart`.
- **Impact:** any presence tick rebuilds *all* mounted avatar/presence widgets in
  every live screen, not just the affected row. On a device with chat list + chat
  open, a 12 s tick re-runs the presence builder for every row. This is a
  low-value, high-frequency global rebuild (the data for a specific row did not
  change for most rows).
- The 12 s poll is a fallback while realtime exists; it is the dominant tick.

### 3.2 Message list re-emits the full list per event — `lib/services/supabase.dart`
- `watchMessages(conversationId)` keeps a broadcast `StreamController` and
  `enrichAndEmit(rows)` re-emits the **entire** message list on every change.
- `enrichAndEmit` runs **3 extra queries per emission**:
  `message_reads`, `message_reactions`, `message_hides` (filtered by the full
  message-id set), then rebuilds every `Message` via `_messageFromRow`.
- A single new message therefore triggers: 1 `messages` stream event + up to 3
  enrichment queries + full-list re-emit + full-list rebuild in the UI.
- `readsStream` (any `message_reads` row) calls `fetchAndEmit()` -> full refetch
  of the conversation and full re-emit — so **every read receipt** in the
  conversation refetches and rebuilds the entire list.
- `fetchAndEmit` does `.select()` (over-fetch) with no column narrowing and no
  pagination; the full history is re-sent on every refresh/connectivity replay.

### 3.3 Per-row reply-target lookup is O(n) inside the list build
- `_MessageRow.build` resolves the reply target with
  `messages!.where((m) => m.id == msg.replyToId).firstOrNull` and is passed the
  whole `messages` list (`messages` param). With the full list re-emitted per
  event, this is O(rows × messages) per rebuild on top of 3.2.
- `_displayMessages` rebuilds and re-sorts the merged list (server + optimistic
  pending) on **every** emission, including emissions that did not change the
  visible order.

### 3.4 Per-row entrance animation + per-row controllers
- Every message row is wrapped in a `TweenAnimationBuilder` (320 ms, translate +
  opacity) that re-runs its `builder` on every animation tick while the row is
  mounting — for **every** row, including grouped rows that should not animate
  (the builder does not check `groupedTop`/`groupedBottom`).
- List rows are wrapped in `FadeSlideIn` (`lib/ui/motion.dart`), a StatefulWidget
  owning an `AnimationController` plus a `Future.delayed` stagger per row. For a
  long list this is N controllers and N pending delays on mount/rebuild.
- `Avatar` renders an online dot with a `BoxShadow` (blur) per row when
  `showOnlineDot` is true — a per-row blur/compositing cost across every list row.

### 3.5 Image plumbing
- `CachedImage` (lib/widgets/cached_image.dart) maps `width/height` to
  `memCacheWidth/Height` and `maxWidthDiskCache` correctly, but passes
  `filterQuality: FilterQuality.medium` by default and a 160 ms fade-in by
  default; every avatar/list image pays fade + medium filtering.
- `Avatar` builds a gradient `Container` + `BoxDecoration` per instance; with
  `showOnlineDot` it adds a `Stack` + shadowed dot.

## 4. Baseline build/test state

- `flutter analyze`: clean (0 issues).
- `flutter test`: run in background; result recorded in `MEASUREMENTS.md`.
- No profile/device timings captured yet in this sandbox (see RISKS).

## 5. Prioritization (high impact, low risk first)

1. **Presence granularity** — stop global epoch rebuilds; scope presence
   updates to the rows/screens that actually changed. (3.1)
2. **Message stream efficiency** — avoid full-list re-emit and 3-query
   enrichment per event; narrow/refetch only what changed; avoid read-receipt
   full refetch. (3.2, 3.3)
3. **Row animation cost** — animate only genuinely new/grouped-edge rows; remove
   per-row controller burden where the row is not newly mounted. (3.4)
4. **Avatar/list image defaults** — keep decode caps, reduce default filter/fade
   on small avatars. (3.5)

Each stage is independently testable and reversible.

## 6. Risks / caveats

- This sandbox cannot run a physical Android device or `flutter drive` performance
  integration tests; frame/startup numbers require a device or `--profile` on a
  supported host. Do not claim device improvements until measured.
- `livekit_ffi` native asset download must succeed for tests (network-dependent
  build hook); it succeeded on retry.
- Any change to `watchMessages`/enrichment must preserve delivery guarantees,
  read receipts, reactions, hides, and expiry — covered by existing tests
  (`conversation_realtime_test.dart`, `message_outbox_test.dart`, etc.).

## 7. Completed stages

### Stage 1 — Presence fan-out (DONE)
- Added per-peer listenables in `lib/services/presence.dart`:
  `watchOnline(id)` -> `ValueListenable<bool>`,
  `watchGamePlaying(id)` -> `ValueListenable<bool>`,
  `watchPeerVersion(id)` -> `ValueListenable<int>`.
- `refresh()` mirrors online state into per-peer notifiers and bumps a
  per-peer version **only for peers whose last-seen/visibility actually
  changed** (tracked in a local `changed` set), instead of blindly bumping the
  global `epoch` for all watched peers.
- `_reloadWatchedGames()` mirrors game-play state per peer and bumps versions.
- Switched the 4 subscription sites to per-peer listenables:
  `conversation_list_screen.dart` (avatar online dot, game label),
  `chat_screen.dart` (header avatar, status line),
  `user_profile_screen.dart` (presence line).
- `Presence.epoch` remains for legacy/global callers and still increments, but
  is no longer subscribed by the hot list/header paths.
- Test: `test/presence_listenable_test.dart` (5 tests: immutable false/zero
  singletons, per-peer caching, ValueNotifier change-only semantics).
- `flutter analyze`: clean. `conversation_realtime_test`,
  `group_realtime_test`, `widget_test` pass.

### Stage 2 — Message stream efficiency (DONE)
- `lib/services/supabase.dart`:
  - Added `Supa.messagesRowsEqual` (id + updated_at + expires_at) and a
    per-conversation `_messageLastRows` guard. The live `messages` stream now
    skips re-enrichment/re-emission when it re-delivers an unchanged window
    (`enrichAndEmit(..., allowDedupe: true)`), which is the common case when a
    subscription redelivers a stable window.
  - The read-receipt / explicit-refresh paths use `fetchAndEmit(force: true)`
    so read ticks, edits and deletes always rebuild correctly (dedupe never
    suppresses a state change).
  - Read-receipt refetches are debounced (250 ms) so a burst of receipts
    (bulk read on open/scroll) produces one refetch instead of one per row.
- Tests: `test/presence_listenable_test.dart` now includes 5
  `messagesRowsEqual` cases (equal windows, new message, edit, expiry change,
  length mismatch).
- `flutter analyze`: clean. 24 tests pass (presence listenables, realtime
  debounce, widget/model parsing).

### Stage 3 — Message list O(n^2) rebuild cleanup (DONE)
- `lib/screens/chat/chat_screen.dart`:
  - Reply targets are now resolved **once per list rebuild** through a
    `id -> Message` map passed into `_messageRowFor`. Previously each
    `_MessageRow` re-scanned the whole list
    (`messages.where((m) => m.id == replyToId).firstOrNull`) per row, making a
    rebuild O(rows x messages). `_MessageRow` no longer receives the full list.
  - The unread-divider index is computed **once** per rebuild and shared by the
    `itemBuilder`, instead of a `display.indexWhere(...)` scan per item (O(n)
    per row => O(n^2) per rebuild).
  - Both the small-screen and large-screen message lists got the same treatment
    (they were duplicating the O(n^2) pattern).
- No visual change: entrance animations and grouping logic are untouched.
- Tests: message bubble avatar, legacy messaging, message outbox, and chat
  archive/delete suites pass. `flutter analyze`: clean.

### Stage 4 — Shared conversation stream (DONE)
- `lib/services/supabase.dart`:
  - Added `_conversationStreams`: one broadcast controller per signed-in user,
    ref-counted via `onListen`/`onCancel`. `watchConversations()` now reuses the
    cached upstream instead of opening a new Realtime channel + 60s poll +
    refetch stream per caller.
  - Before: the chat list (`conversation_list_screen`) and the nav badges
    (`NavBadges`) each mounted their own full pipeline — when both were live,
    the app ran two `messages`/`conversations`/`conversation_participants`
    channels, two 60s polls and two full-list refetches per realtime burst.
  - After: all subscribers share a single upstream; the cache is removed when
    the last listener cancels (channel released), and cleared on sign-out so a
    later session can't inherit stale channels.
  - The dedupe/teardown logic is a dependency-free `KeyedStreamCache`
    (`lib/services/keyed_stream_cache.dart`) extracted so it is unit-testable;
    signed-out users get an inert empty stream instead of a user-less channel.
  - Tests: existing realtime/nav/chat suites pass (372 total green) plus
    `test/keyed_stream_cache_test.dart` (4 new: same-key dedupe, rebuild after
    remove, clear-all, 50 subscribers -> 1 build).
