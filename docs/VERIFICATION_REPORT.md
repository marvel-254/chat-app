# Verification Report — `feat/call-reliability-ux`

Branch: `feat/call-reliability-ux` (rebased onto current `origin/main`).
Branch head: `bcf7b0f` (review fixes) on top of rebase.
Toolchain: Flutter 3.47.9 stable (`/home/marvel/flutter_sdk/bin/flutter`).

## What was run

| Check | Command | Result |
|---|---|---|
| Static analysis (whole repo) | `flutter analyze --no-fatal-infos` | 1 warning (pre-existing, unrelated: `login_screen.dart:758` unused `semanticLabel`); 0 errors |
| Static analysis (changed files) | `flutter analyze <changed>` | No issues |
| Call regression suite | `flutter test` (full) | see job result; call subset **39 passed** (37 + 2 new: rejected-drop, deferred-pending) |
| Login suite | `flutter test test/login_screen_test.dart` | **12 passed** — X button correctly asserted absent (screen renders no X); resolves the pre-existing login failure |
| New reconcile tests | `flutter test test/call_session_reconcile_test.dart` | 6 passed |
| New lifecycle tests | `flutter test test/call_lifecycle_test.dart` | 5 passed (incl. rejected-drop and deferred-pending from review fixes) |
| New lifecycle tests | `flutter test test/call_lifecycle_test.dart` | 3 passed |
| Web release build | `flutter build web --release` | ✓ Built (`build/web`), ~871s |

## What the new tests prove

`test/call_session_reconcile_test.dart`:
- terminal action applies when DB accepts it → `applied`
- guard raise (`42501`) on a terminal row → `alreadyTerminal` (no throw, authoritative row used)
- transient failure retried up to 3 then applies → `applied`
- persistent failure after `maxAttempts` → `deferred`
- empty actor id never forwarded → `deferred`
- `looksOpen` true for ringing/connected, false for completed

`test/call_lifecycle_test.dart`:
- `beginPrompt` suppresses duplicate prompt per call id; `endPrompt` re-allows
- background clears prompts; a queued terminal action survives and reconciles
  on foreground (`applied`, pending cleared)
- `queueTerminal` reconciles immediately when online

## What is NOT verified (honest limitations)

1. **No device/emulator testing.** Background, locked-screen, Doze, and
   network-transition (WiFi↔cellular, TURN relay) call behaviour are *not*
   verified. The code paths are unit-tested for lifecycle/reconcile logic, but
   real background-call reliability requires a physical/emulator device.
2. **No real TURN / cross-network media verification.** ICE recovery was changed
   to arm on `disconnected`, but actual renegotiation over a restricted
   network/TURN was not exercised. `CALL_RELAY_ONLY` and TURN availability
   remain untested here.
3. **LiveKit not exercised end-to-end.** The fixes above are P2P (`CallScreen`)
   plus shared lifecycle/reconcile services; LiveKit screen parity for ICE
   reconnect (G2K/G2M/G8C) is *not* changed in this branch.
4. **No production engine change.** CI/APK/PWA still build P2P (see G1A);
   this branch does not switch engines. LiveKit remains local/dev-only.
5. **No DB migration.** Call RPCs/signaling were not modified. The G4A
   `ready`-while-`ringing` idea was documented but not applied, because the
   observed flow works via the callee re-broadcast and the DB guard should not
   be relaxed without a regression test against a staging Supabase.
6. **No on-device push answer/decline (G7A).** Deferred; action-button build
   not included.
7. **Web build is compile-only.** It confirms the app compiles with the new
   services and `call_screen.dart` wiring; it does not exercise a real WebRTC
   call in the browser.

## Suggested next steps (human-gated)

1. Open a reviewed PR from `feat/call-reliability-ux` → `main` (no auto-merge).
2. On-device QA matrix: P2P call establish (both sides, audio+video), accept/
   decline, background→foreground call continues, network switch mid-call,
   forced-terminate (app kill) then reconcile, duplicate incoming suppression
   on two devices.
3. If P0 items pass, proceed to P1 (#5 push actions, #6 LiveKit parity).
4. Decide intended production engine (G1A) before any workflow/flag change.

## Diff summary

- `lib/screens/call_screen.dart` — lifecycle observer wiring, ICE `disconnected`
  recovery, reconcile-backed terminal writes, caller `_signalingReady` fix.
- `lib/services/incoming_call_poller.dart` — prompt dedupe + reconcile-backed reject.
- New: `lib/services/call_session_reconcile.dart`, `call_lifecycle.dart`,
  `call_lifecycle_observer.dart`.
- New tests: `test/call_session_reconcile_test.dart`, `test/call_lifecycle_test.dart`.
- Docs: `docs/BRO_CALLS_AUDIT.md`, `docs/CALLS_LIFECYCLE.md`,
  `docs/PRIORITIZED_ISSUES.md`, this report.
