# BRO — Performance Measurements (measured vs. static evidence)

Status: **in progress — static/complexity evidence captured; device timings
require a physical device or `flutter run --profile` (not available in this
sandbox).** No device timings are claimed here. Every number below is either a
measured test result, a measured wall-clock on the test VM, or explicitly labeled
a static code finding.

## 1. Regression gate (measured)

- `flutter analyze` -> **No issues found** (all changed files + full package).
- `flutter test` full suite -> **+372: All tests passed!** (after all stages;
  the enlarged targeted suite for the shared-stream cache adds 4 more, all
  green).
- New tests added and green:
  - `test/presence_listenable_test.dart` — per-peer listenables, immutable
    null-peer singletons, per-peer caching, `ValueNotifier` change-only
    semantics, and `Supa.messagesRowsEqual` (equal window / new message / edit /
    expiry change / length mismatch).
  - `test/chat_list_complexity_test.dart` — reply-target map == linear scan on a
    500-row list; large-list (100/1000/5000) map resolution; row equality.
  - `test/keyed_stream_cache_test.dart` — same-key dedupe returns the identical
    controller, remove-then-rebuild, clear-all, and 50 subscribers triggering a
    single build (the shared-conversation-stream invariant, without needing a
    live Supabase client).

## 2. Complexity evidence (measured on test VM; the point is asymptotics)

The chat list previously resolved each row's reply target with a linear scan
(`messages.where((m) => m.id == replyToId).firstOrNull`) and re-scanned for the
unread divider per item. Both are O(rows × messages) / O(n) per item → O(n²) per
rebuild. The fix precomputes an id→message map and the divider index once.

Measured behavior (test asserts, not a device frame budget):
- Map-based resolution returns the identical message as the linear scan on a
  500-row list (correctness preserved).
- 5000-row list: every reply target resolves via the precomputed map (O(n)).

The O(n²)→O(n) behavior is structural (one map build + n lookups vs. n scans),
not a wall-clock claim; CI/test-VM timings are not representative of device
frame times.

## 3. Static findings addressed (code-level, no timing claimed)

1. **Presence fan-out (was: global `Presence.epoch`).** Every avatar/presence
   widget in mounted screens subscribed to one global counter bumped by a 12 s
   poll + realtime + refresh → any tick rebuilt all of them. Now per-peer
   listenables (`watchOnline`/`watchGamePlaying`/`watchPeerVersion`) that emit
   only for the peer whose data changed. Impact: unrelated rows/headers stop
   rebuilding on each tick. (Static: removed 4 `ValueListenableBuilder<int>`
   global subscriptions; added per-peer notifier writes.)
2. **Message stream re-emitted the full list + 3 enrichment queries per event**
   (`message_reads`, `message_reactions`, `message_hides`) and the read-receipt
   path refetched on every receipt. Now: unchanged windows are deduped (id +
   updated_at + expires_at), read/refreshed paths force a rebuild (correctness),
   and read bursts are debounced (250 ms) into one refetch. (Static: added
   `messagesRowsEqual` guard + `_messageLastRows` + read debounce timer.)
3. **Duplicate conversation streams.** `watchConversations()` opened a new
   Realtime channel + 60 s poll + refetch per caller; the chat list and nav
   badges each did so → double subscriptions/polls/refetches when both live.
   Now one per-user, ref-counted controller shared by all listeners, released
   when the last cancels and cleared on sign-out. (Static: `_conversationStreams`
   cache + onCancel removal + sign-out clear.) The cache is a dependency-free
   `KeyedStreamCache` (single build per key until removed) so the dedupe and
   teardown are unit-tested directly (`test/keyed_stream_cache_test.dart`).
4. **`FadeSlideIn` stagger timer leak.** Used an untracked `Future.delayed`
   holding the State/timer up to `staggerDelay × index` (~1.7 s deep). Now a
   tracked `Timer`, cancelled in `dispose` (normal path unchanged).

## 4. Deliberately not changed (and why)

- `TweenAnimationBuilder` (320 ms) per message row: it ticks only during the
  per-row entrance (once on mount) and does not restart on unrelated parent
  rebuilds (tween identical). Changing it would alter the intended animation —
  out of scope per the brief.
- `CachedImage` mem-cache sizing / `filterQuality: medium` default: already
  sized to layout × DPR; changing defaults risks visual regressions for no
  measured hot-path gain.
- `Avatar` online-dot `BoxShadow`: static and picture-cached (not re-rasterized
  per frame); visual change not justified.
- Conversation RPC `get_conversations_for_user`: single aggregated query (no
  client-side N+1); leave as-is.

## 5. Device timings (NOT measured — requires tooling)

Frame/startup/Jank numbers need a physical device or `flutter run --profile`
with a trace. This sandbox has no attached device and no `flutter drive`
performance harness configured. To quantify end-to-end impact, run on a
mid-range Android device:

```
flutter run --profile -d <device>
# then: DevTools Performance / "frame chart" while scrolling a long chat
# and while the 12 s presence tick fires with chat list + chat open.
```

Expected direction (not asserted as measured): fewer rebuilds per presence tick,
fewer full-list rebuilds per realtime event, half the conversation-channel
poll/refetch work when list + nav are both live.

## 6. Web build (measured)

- `flutter build web --release` → **✓ Built build/web**, `EXIT: 0`,
  `build/web/main.dart.js` (~2.3 MB) — verified both before and after the
  `KeyedStreamCache` refactor (`webbuild.log` and `webbuild2.log`).
- The dry-run `dart:html`/`dart:js` warnings are pre-existing web-only files
  (`push_actions_web.dart`, `app_boot_bridge_web.dart`) and are not failures.
- `flutter build web` needs `.env.local` (Supabase dart-defines) in the build
  tree; the web artifact is produced by the release build.
