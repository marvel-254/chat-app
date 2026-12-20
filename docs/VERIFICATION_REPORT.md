# Verification Report — `feat/call-reliability-ux`

Branch: `feat/call-reliability-ux` (rebased onto current `origin/main`).
Branch head: `95bac41` (docs) on top of `881be23` (review fixes) + `bf6b67e` (reliability primitives).
Toolchain: Flutter 3.47.9 stable (`/home/marvel/flutter_sdk/bin/flutter`).

## Scope

This branch carries **only** the call-reliability work: the 4 new/rewritten
call services, the `CallScreen` lifecycle/ICE/reconcile wiring, and their
tests. The `PRIORITIZED_ISSUES.md` doc was removed in a later `origin/main`
commit and is intentionally not re-added here.

## What was run

| Check | Command | Result |
|---|---|---|
| Static analysis (whole repo) | `flutter analyze` | **No issues** (0 warnings/errors) |
| Full test suite | `flutter test` | all green (see job) |
| Call regression suite | `flutter test test/call_*.dart test/livekit_call_policy_test.dart test/livekit_calls_test.dart test/push_navigation_test.dart` | 39 passed (37 baseline + 2 new: rejected-drop, deferred-pending) |
| Login suite | `flutter test test/login_screen_test.dart` | 12 passed (X correctly asserted absent, matching the screen) |
| New reconcile tests | `flutter test test/call_session_reconcile_test.dart` | 6 passed |
| New lifecycle tests | `flutter test test/call_lifecycle_test.dart` | 5 passed |
| Web release build | `flutter build web --release` | built (prior commit, ~871s) |

## What the new tests prove
- `call_session_reconcile_test.dart` (6): bounded-retry terminal writes,
  applied/alreadyTerminal/deferred/rejected outcomes, empty-actor guard,
  `looksOpen` semantics.
- `call_lifecycle_test.dart` (5): prompt dedupe via `beginPrompt/endPrompt`,
  background clears prompts but keeps pending terminals, immediate reconcile,
  **non-retryable `rejected` dropped from queue**, **deferred stays pending**
  for foreground retry.

## Review-driven fixes (PR #343 review, CodeRabbit)
- Removed the caller's fatal `_send('ready')` after `start` (it is rejected by
  `signal_bro_call` while `ringing` and previously tore down outgoing calls);
  `_signalingReady` is still set so the accepted path / incoming `ready` drive
  negotiation.
- Bounded the 8s `_recover` re-arm loop with a per-episode `_recoverArms`
  counter so recovery cannot retry past the reconnect budget.
- Drops `rejected`/`alreadyTerminal` entries from the pending queue so the
  timer does not retry a non-retryable result.
- On resume, re-reads the authoritative row for the active call and delivers
  it via `onCallRowChanged`.

## Honest limitations (NOT claimed as fixed)
- Background/locked-screen behaviour and TURN reachability require **on-device
  QA** (not simulated here); no device was tested.
- The callee's `accept` path still calls `Calls.advance('accept')` directly
  (G4B remains open); reconcile is wired for terminal actions only.
- Dedupe is poller-only and process-local; `PushNavigation._handlePush` is not
  gated and two devices can both prompt (G11A/G11B remain open for follow-up).
- No production engine switch was made (P2P remains default in CI/APK/PWA).
