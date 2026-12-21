# BRO — Performance Engineering: Final Report

Status: **investigation + high-impact/low-risk optimizations complete.**
Branch: `perf/performance-engineering`
Base: `a5306bc` (main) — `main` untouched; work isolated to a worktree.
Date: 2026-12-21

## 0. Bottom line

Seven focused commits land measurable, low-risk improvements to the hot paths
the brief named (presence fan-out, message stream, chat/message list, shared
conversation stream). All gates are green: `flutter analyze` clean, full suite
`+372 all passed`, web build `✓ Built build/web`. `main` is untouched; nothing
has been merged. Device frame timings are the one thing this sandbox cannot
produce honestly — see §6 for exactly what to run on a device.

## 1. Commits (a5306bc..HEAD)

| Commit | Change | Risk |
|---|---|---|
| `e17692b` | Presence fan-out: per-peer `watchOnline` / `watchGamePlaying` / `watchPeerVersion` replace global `Presence.epoch` rebuilds | low |
| `f405c35` | Message stream: dedupe unchanged realtime windows (`messagesRowsEqual`), read-burst debounce (250 ms) | low |
| `eca64fb` | Chat list: O(n²) reply-target + divider resolution → O(n) via precomputed map/index (both small & large builders) | low |
| `d7cace2` | Shared conversations stream for list + nav badges (single channel/poll/refetch per user) | low |
| `a03a203` | `FadeSlideIn`: tracked `Timer`, cancelled on dispose (stagger timer leak) | negligible |
| `1585eb7` | Docs: `MEASUREMENTS.md`; strengthened complexity tests | none |
| `725f10f` | Extract `KeyedStreamCache` (pure, testable); 4 new tests lock in dedupe/teardown | none |

## 2. What changed, briefly

1. **Presence fan-out (highest impact).** Every mounted presence widget used to
   subscribe to one global `Presence.epoch` counter that was bumped on every
   tick, poll and refresh — so a single peer going online/offline rebuilt every
   avatar header, list row and profile line app-wide. Now each peer has its own
   immutable `ValueNotifier`; a change notifies only the widgets watching that
   peer. `epoch` remains as a legacy fallback but hot paths no longer subscribe
   to it.
2. **Message stream dedupe.** Realtime could re-deliver the same logical window
   (e.g. a read-receipt refetch that touched nothing) and each emission ran 3
   enrichment queries plus a full list build. Unchanged windows (id + updated_at
   + expires_at) are now skipped; read/refetch paths force a rebuild so no
   correctness is lost; read-receipt bursts coalesce into one refetch.
3. **Chat list O(n²) → O(n).** Reply targets and the unread-divider index were
   resolved per row with a list scan. Now an id→message map and divider index
   are built once per rebuild, and both the small and large list builders use
   them.
4. **Shared conversation stream.** The chat list and nav badges each opened
   their own Realtime channel + 60 s poll + full refetch pipeline. One per-user,
   ref-counted broadcast controller is now shared; released when the last
   listener cancels and cleared on sign-out.
5. **Stagger timer hygiene.** Untracked `Future.delayed` (up to ~1.7 s for deep
   list positions) held the State until it fired; now a `Timer` cancelled on
   dispose. Normal-path behavior unchanged.

## 3. Evidence

Measured (this environment):
- `flutter analyze` → **No issues found** (full package).
- `flutter test` → **372 passed** full suite (all stages green).
- New regression tests green (17 targeted):
  - presence listenables: immutable singletons, caching, change-only notify.
  - complexity: map == scan on 500 rows; 100/1000/5000-row map resolution.
  - `KeyedStreamCache`: same-key dedupe returns identical controller, remove →
    rebuild, clear-all, 50 subscribers → 1 build.
  - `messagesRowsEqual`: order-ignoring equality, detects edit / expiry / count.
- `flutter build web --release` → **✓ Built build/web** (wasm-dry-run warnings
  are pre-existing `dart:html`/`dart:js` web files, not failures).

Static (code-level, no invented timings — see `MEASUREMENTS.md` for the full
table and the explicit "not measured" list):
- Presence: removed 4 global-counter subscriptions; per-peer notifiers emit only
  for the changed peer.
- List: per-rebuild O(n²) scanning replaced by O(n) map + index; worst case
  (every row replies to row 0) is now a handful of hash lookups per item.
- Streams: 2 duplicate realtime/poll/refetch pipelines → 1 shared per user; no
  user-less channel when signed out.

## 4. Preserved (non-goals honored)

- **No functional/visual regression**: all 372 tests pass; animations,
  avatars, shadows, E2E flows, RLS/auth and delivery paths are untouched.
- **No large rewrites**: every change is a targeted, reviewable patch.
- **Floating glass nav redesign** was explicitly out of scope (design change,
  not a perf fix) and was **not** implemented.
- Animation quality kept: `TweenAnimationBuilder` 320 ms per-row entrance is a
  one-time mount tick and is intentionally unchanged; `CachedImage` sizing and
  the `Avatar` online-dot shadow are static/visual and unchanged.

## 5. Risks / follow-ups

- `_conversationStreamCache` and `_messageStreams` are process-lifetime caches
  cleared on sign-out. If a background task ever watches conversations while
  signed out it gets the inert empty stream (correct, by design).
- The read-receipt debounce (250 ms) is intentional; if product ever wants
  sub-frame read acknowledgement, that constant is the knob.
- `Presence.epoch` is still incremented for other consumers; removing it
  entirely is a follow-up cleanup, not needed for the win.

## 6. What still needs a device (NOT measured here)

This sandbox has no physical Android device and no `flutter drive` harness, so
no frame times / startup / jank numbers are claimed. To quantify end-to-end
impact on a mid-range Android device:

```bash
flutter run --profile -d <device>
# DevTools Performance → frame chart while:
#   1. the 12 s presence tick fires with chat list + a chat open
#   2. scrolling a long chat thread
#   3. a realtime message burst with several read receipts
```

Expected direction (architectural, not asserted as measured): fewer rebuilds per
presence tick, fewer full-list rebuilds per realtime event, and half the
conversation-channel poll/refetch work when chat list + nav both live.

## 7. Handoff

- Branch: `perf/performance-engineering` (worktree
  `/tmp/opencode/bro-perf-worktree`).
- Do **not** auto-merge; review per `AGENTS.md` (analyze, full test, web build,
  then merge into `main` deliberately).
- Full evidence trail: `BASELINE.md` (findings + stage notes),
  `MEASUREMENTS.md` (measured vs. static vs. intentionally-unchanged),
  this report, and the 7 commits above.
