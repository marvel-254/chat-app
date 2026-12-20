---
title: BRO Call Reliability & UX Audit
status: phase-1 complete (baseline); phases 2-4 tracked below
today: 2026-12-20
scope: lib/services/{calls,call_ice,call_state_machine,livekit_calls,incoming_call_poller,push_navigation,push_notifications}.dart · lib/screens/{call_screen,livekit_call_screen,recent_calls_screen}.dart · supabase/migrations/2026*.sql · supabase/functions/{livekit-token,call-turn,push-new-message} · .github/workflows
baseline: branch off origin/main @ 39109c6 · flutter analyze 1 unrelated warning · 28 call tests pass
---

# BRO Voice & Video Call Experience — Findings Report

## G.1 Media engine actually used in each release workflow

**Finding G1A (High): the WebRTC engine is selected by a build-time flag that is only honored in one release workflow.**

`lib/main.dart:324` selects the engine at route build time:

```dart
final useLiveKit = const bool.fromEnvironment('USE_LIVEKIT');
if (useLiveKit) return LiveKitCallScreen(...);
return CallScreen(...);
```

`USE_LIVEKIT` defaults to `false` when unset, so every build that does not pass the define runs the **P2P WebRTC** implementation. Evidence of which workflows pass it:

* `scripts/build.sh` sources `.env.local` for `USE_LIVEKIT`/`LIVEKIT_URL`, but **`.env.local` is git-ignored** (`.gitignore:51`) and **CI never sets them**.
* `.github/workflows/ci.yml` runs `./scripts/build.sh web` and `flutter build apk --debug` with no `USE_LIVEKIT`/`LIVEKIT_URL`.
* `.github/workflows/pages.yml` passes Supabase/Firebase/Turnstile/Giphy only — **no LiveKit values** → the deployed PWA builds with `USE_LIVEKIT=false`.
* `.github/workflows/build-apk.yml` passes only Supabase/AppVersion/Giphy — **no LiveKit values** → the release APK builds with `USE_LIVEKIT=false`.
* Local `./scripts/build.sh apk|web` (developer machine) reads `.env.local`, which currently contains `USE_LIVEKIT` and `LIVEKIT_URL` → local builds flip to **LiveKit**. There is no app setting; runtime builds never switch engines.

> **Net:** CI/APK/PWA releases ship the **P2P WebRTC + Supabase Realtime signaling** engine. Only developer-machine builds that have LiveKit secret values in `.env.local` build the **LiveKit SFU** engine. `LiveKitCallScreen` cannot be reached by any CI artifact today.

## G.2 Independent review of each engine

### P2P WebRTC (`lib/screens/call_screen.dart`, `flutter_webrtc`)

Strengths: typed state machine (`call_state_machine.dart`); explicit capture + fallback; deadline timers; explicit `_finish` cleanup; structured `_diagnostic` that never logs SDP/credentials; ICE report that inspects candidate type (`_reportCandidateType`); `CALL_RELAY_ONLY` support.

Gaps (all High unless noted):

* **G2A — Account/peer race:** `initState` listens to `Supa.authStateChanges` and calls `_finish()` whenever `currentUser?.id != _myId`. An auth *refresh* (token rotation, session restore) emits an event with the same `id`, which is fine, but a cold start via push can push `/call/...` before the auth session is restored, so `_myId` is `''` and the first emitted event immediately finishes the call as ended. Calls arrive on the screen already disposed.
* **G2B — No lifecycle observation:** `CallScreen` never registers as a `WidgetsBindingObserver`. P2P never handles foreground/background on the active call.
* **G2C — Cleanup not awaited before pop:** `dispose()` and `_finish()` fire `unawaited` cleanup while `Navigator.pop()` runs immediately. Tracks/PC can outlive the frame; quicker re-entry risks double-capture on mobile.
* **G2D — ICE list is static:** `[_stun]` + one TURN block; no ICE restart on `iceConnectionState=disconnected` (only `failed`, and web `disconnected` can linger). `_recover()` fires after 3s on network change, but `disconnected` does not arm a timer.
* **G2E — Deadline double-arm:** `_start()` arms a 30s "Could not prepare" deadline, then `_applyRecord(ringing)` arms a 52s "No answer." deadline and `_applyRecord(accepted)` arms a 35s one; whichever fires first calls `_finish(action:'fail')` — a caller whose server record is slow can be failed by a stale 30s deadline even after acceptance.
* **G2F — Duplicate preparation window:** polling (`_refresh`) starts before `_offerInitial` can be gated by `_signalingReady`, and `Calls.advance` is called from both `_refresh` and `_advanceQuietly` — two in-flight `advance`s can both see `accepted` and double-send offers (the canonical status poll mitigates, but the client double-signals).
* **G2G — No same-call dedupe in poller:** `_promptedCall` guards the dialog, but two rapid `incoming` polls can both read the same `call_sessions` row before the first finishes; no lock around prompt creation.

### LiveKit (`lib/screens/livekit_call_screen.dart`, `livekit_calls.dart`)

Strengths: clean `Room` + `RoomOptions`; token bound to authoritative call id server-side (`livekit-token` → `reserve_livekit_call`/`settle_livekit_call`); `autoAccept`; caller role policy; quota settlement.

Gaps:

* **G2H — No TURN fallback in LiveKit:** `RoomOptions` has no `iceServers` override and no `RTCIceServer` list; if the LiveKit SFU is unreachable on a restricted network the call fails instead of falling back to P2P/TURN.
* **G2I — Auth race duplicated (`_myId=''` + `_handleAccountChange()`).** See G2A; LiveKit additionally *always* finishes on any auth event.
* **G2J — No lifecycle observer:** LiveKit does not survive backgrounding.
* **G2K — Remote-leaves no reconciliation:** on `ParticipantDisconnectedEvent` it always marks `normalHangup`; a peer's device crash/network drop is treated as a normal hangup and never reconciled with the server row.
* **G2L — Duplicate finish paths:** `_finishRequested` guards `_finish`, but the deadline timer and the screen's `dispose` can both fire `_advanceQuietly`.
* **G2M — `RoomDisconnectedEvent` on `clientInitiated` always calls `_finish` even when the caller is merely leaving to re-`join()` (reconnect path).**

## G.3 Duplicate functionality and lifecycle inconsistencies

* **G3A (High): two complete call screens.** `CallScreen` (P2P) and `LiveKitCallScreen` both implement: state machine, ringing UI, accept/reject, mute/camera/speaker, clock/PiP, deadlines, polling, history outcome mapping. Any UI fix must be applied twice, and any divergence (there are several — e.g. LiveKit uses `theme` colors, P2P hardcodes `0xFF36B875`/`0xFF202229`) is a production inconsistency. `LiveKitCallPolicy` exists only for the LiveKit side.
* **G3B (High): two `CallStateMachine` instances with different allowed arcs.** `CallStateMachine._allowed` forbids `accepted → ended(cancelled)`; `LiveKitCallPolicy.terminalPhase`/`terminalReason` parallel logic with slightly different reasons (P2P lacks busy). Two sources of truth for the same concept.
* **G3C (Medium): `call_audio.dart` is a stub** (`resumeRemoteVideoAudio(){}`) wired through a conditional import; only one trivial function, easy to forget.
* **G3D (Medium): ringtone/ringback feedback is synthesized per-screen** and `IncomingCallPoller` copies the dialog colors instead of reusing a shared call-screen component.
* **G3E (Medium): missed-call "message" duplicates.** `bro_queue_call_push` emits `missed_call` on `ringing→missed`; the old `dispatch_missed_call_push` trigger on `call_history` (`20261121020000_call_history.sql:51`) also fires — two push sources can both produce a "missed call" notification.

## G.4 Verify call-session state transitions against database RPCs

Cross-check of client transitions vs `start_bro_call`/`advance_bro_call` (`20261120120000_call_sessions.sql`):

| Client transition | DB `advance` action | DB requires | OK? |
|---|---|---|---|
| outgoing → (start) | `start` creates row (status `busy` if peer busy) | 2 participants, no circle, not blocked, no active call | OK |
| outgoing → ringing | `refresh` sees `ringing` | — | OK |
| callee accept | `accept` | me=callee AND status=`ringing` | OK |
| accept → connected | `connected` | status in {accepted, connected} | OK |
| heartbeat | `heartbeat` | status=connected | OK |
| caller cancel before answer | `end` | status=ringing AND me=caller → `cancelled` | OK |
| caller/callee hangup | `end` | status in {accepted,connected} → `completed`/`cancelled` | OK |
| fail | `fail` | status≠ringing OR me=caller → `failed` | OK |
| callee decline | `reject` | me=callee AND status=ringing | OK |
| callee accept when caller already cancelled | `accept` raises `42501` "Call is no longer ringing" | — | client maps to "Already in a call" (should be "call ended") |

Notable discrepancies:

* **G4A (High): `signal_bro_call` only permits signaling in `status in ('accepted','connected')` and refuses `p_kind='ready'` unless sent by the caller.** The P2P callee sends `ready` from `_refresh()` while the call may still be `ringing` → `signal_bro_call` raises at insert; caller `_offerInitial` is gated on `_signalingReady` only, so **an early silent drop is never retried** (only re-sent on `accepted`, then DB allowance kicks in). Negotiation may stall until the caller's poll sees `accepted`.
* **G4B (High, still open): `advance_bro_call('accept')` can throw after the callee already accepted** (caller cancelled in the same window); P2P shows the raw "Already in a call" message rather than "Call ended". `CallSessionReconcile` is wired only for **terminal** actions (`end`/`reject`/`fail`), not the callee's `accept`, so this is not fixed here — follow-up item (wire accept through reconcile).
* **G4C (Medium): `busy` initial status** is returned by `start` and the caller sees the call go straight to `ended(busy)` from `_applyRecord` — but `Calls.start` returns the row and `call_unavailable_message` maps `42501` only for guard failures, so `busy` flows through fine.
* **G4D (Medium): the P2P polling pattern can run two `advance`s in the same 2s window;** DB serializes via row lock, so mostly safe.
* **G4E (Low): `hide_bro_calls` hides only ended calls; the client `cached` TTL is 5 min and `call_history_hidden` is tracked only server-side.**

## G.5 Call-session state transitions (typing summary)

`CallStatus` enum maps exactly to the DB CHECK on `status`. The state machine
does **not** need a `busy` *phase*: an outgoing call that resolves to `busy`
flows through `CallStatus.busy` → `CallEndReason.busy` on both screens
(`LiveKitCallPolicy` maps it explicitly; `CallScreen` shows `record.outcome`)
so the peer is correctly labelled "Busy". A dedicated `CallPhase.busy` was
added and then reverted because it would have broken LiveKit's exhaustive
`switch` in `_updateStatus` for no behavioural gain. No change required here.

## G.6 Load-bearing DB API surface (do not rewrite without demonstrated need)

Used by non-call messaging and must not be renamed/dropped: `start_bro_call`, `advance_bro_call`, `signal_bro_call`, `hide_bro_calls`, `claim_bro_turn`, `call_sessions` + `call_history_hidden`, `bro_push_events`/`bro_push_deliveries` (message + reminder load), tables `messages`/`conversations`. Only additive migrations are acceptable in this effort.

## G.7 Push notification answer/reject actions

* **G7A (High): no action buttons anywhere.** FCM payload (from `bro_queue_push` -> `push-new-message`) has no `buttons`/`actions`; the client `push_notifications.dart` shows a plain SnackBar with an "Open" action for non-call targets and **skips incoming-call pushes entirely in the foreground** (`if (target.incoming) return;`). Android notification action buttons (Answer/Decline/Unlock) are not implemented.
* **G7B (Medium): action-less tap on "incoming call" push** (`_handlePush`) routes to `/call/...` even if the call already ended → routes to recent calls.
* **G7C (Low): `PushMessageTarget` has no `callAction` field; direction is inferred only from `callId` presence.**

## G.8 ICE/TURN recovery & network transition handling

* **G8A (High): P2P `iceConnectionState=disconnected` is never recovered** — only `failed` (native) or `_checkNetworkChange` (web) enter `_beginRecovery`. WiFi→cellular, tunneled NAT, and long-idle `disconnected` can hang a call with no renegotiation.
* **G8B (Medium): `ConnectionMonitor` has a 3s debounce, but the P2P screen arms `_recovery` only at `_checkNetworkChange()` and `_recover()` retries `_offer` once and re-arms a raw 8s timer with no ICE-restart backoff for TURN.**
* **G8C (High): no ICE restart on `disconnected` for LiveKit** (G2H), and no `iceServers` override.

## G.9 Resource/track cleanup

* **G9A (Medium): `_finish` disposes local stream and camera stream but does not stop `_pendingCandidates`-queued candidates, and `_replaceLocalTrack` old track is stopped only via `previous?.stop()`; on web `replaceTrack` old tracks are not always stopped. LiveKit disposes the listener but not the `Room`.**
* **G9B (Low): `CallFeedback` dispose is delayed 1200ms so a hangup cue can finish, but the player is shared with the ringtone loop — a second `play()` while `stop()` is in flight can throw (swallowed).**

## G.10 Termination reconciliation for interrupted server updates

* **G10A (High): `_advanceQuietly('end'/'fail')` swallows all errors and there is no retry, and `advance_bro_call` is idempotent.** If the final `end` RPC is lost (airplane mode, server hiccup), the `call_sessions` row stays `accepted`/`connected` until the 1-minute cron expires it — call history shows a phantom active call and the peer can be blocked from a new call ("Already in a call") for up to 60s.
* **G10B (Medium): duplicated `end` + `advance` from both the poller poll and `_advanceQuietly` can race; DB is fine but history writes are duplicated.**

## G.11 Duplicate incoming-call prompts and duplicate sessions

* **G11A (High, partially mitigated): the poller and the push handler both create prompts.** While foreground, `IncomingCallPoller` polls every 3s AND `PushNavigation._handlePush` can push a `/call/...` for the same `incoming_call`. The poller now dedupes its own dialog via `beginPrompt/endPrompt`, but `_handlePush` is not gated, and the registry is process-local (two devices can both prompt). Push/poller coordination and cross-device suppression remain open for follow-up + QA.
* **G11B (Medium, not fixed): two devices of the same user can both poll -> both show the ringing dialog**; `start_bro_call`'s advisory lock starts a single call, but both devices show and both fire `route` on answer. Cross-device suppression needs server-side or shared-session state, not a client gate.
* **G11C (Medium): a foreground `incoming_call` push is dropped** so a push-delivering device may never show the prompt while a paused device relies on the poller — inconsistent behavior across devices.

## G.12 Call UX + history/callback actions

* Both screens are visually disconnected from the Bro design language (charcoal `#121318` / `#1E1F25`, lime `#D4FF00`): P2P hardcodes `0xFF36B875` (answer), `0xFF202229`, `0xFF9CA5FF`; LiveKit uses `theme.colorScheme` defaults. Incoming dialog duplicates those hardcoded tints.
* Call history (`recent_calls_screen.dart`) has a "Call back" action (`Calls.route`) redirecting through `/recent-calls` (requires `extra=Profile` and resolves via `Redirect`).
* No call-settings surfaced on the **incoming** screen beyond the Quick Reply decline flow (present only in P2P).
* PiP: P2P has `_pipCorner` drag; LiveKit has a fixed `Align(topRight)` 120x160. Both lack PiP size/position preference; no ongoing-call status indicator.
* Connection feedback: only a small status pill + "Relay unavailable" chip.

## G.13 Platform / testing reality

* Android release is built in CI (`build-apk.yml`) and a PWA is deployed from `pages.yml`. Both build the **P2P** engine (see G1A).
* No call lifecycle integration tests exist; only pure-logic tests (`call_state_machine*`, `livekit_call_policy`, `livekit_calls`, `call_feedback`, `push_navigation`, `call_media_failure`, `call_record`). No device/emulator instrumentation in CI — "background call reliability" can only be claimed after on-device verification, not from unit tests.
* `_diagnostic`/RTC categories are debug-only and never sink to Sentry or a structured failure category in production.

---

## Severity tally

High: G1A, G2A, G2B, G2C, G2D, G2E, G2F, G2G, G2H, G2I, G2K, G2M, G3A, G3B, G4A, G4B, G7A, G8A, G8C, G10A, G11A (21)
Medium: G3C, G3D, G3E, G4C, G4D, G7B, G8B, G9A, G9B, G10B, G11B, G11C (12)

The fixes in this branch target High items plus a subset of Medium; Low items are tracked as GitHub issues for follow-up.

---

## Implemented in this branch (`feat/call-reliability-ux`)

| Finding(s) | Change | Evidence |
|---|---|---|
| G2B/G2J (no lifecycle observer) | `CallScreen` now mixes in `CallLifecycleObserver` (registers in `initState`, unregisters in `dispose`); resume reconciles, background clears transient prompts. | `call_lifecycle_observer.dart`; `call_screen.dart:52,132,1264` |
| G2D/G8A (ICE disconnected never recovered) | `onIceConnectionState` now arms `_beginRecovery()` for `disconnected` **and** `failed` once `_everConnected`. | `call_screen.dart:378-393` |
| G10A (lost terminal write -> phantom call) | `_advanceQuietly` routes the terminal action through `CallSessionReconcile.applyTerminal`; on `deferred` it schedules `CallLifecycleSync.scheduleTerminal`, which retries online + on a 15s timer. | `call_session_reconcile.dart`, `call_lifecycle.dart`; `call_screen.dart:944` |
| G11A (duplicate prompts, **poller-only**) | The poller gates its dialog through `CallSessionLifecycle.beginPrompt/endPrompt`, so two rapid polls of the same call cannot double-prompt. This is a single-process gate: `PushNavigation._handlePush` opens the call screen without it, and two devices of the same user can still both prompt. Cross-device suppression and push/poller coordination remain open for follow-up + QA. | `incoming_call_poller.dart:260,283,308-318` |
| P2P caller `_signalingReady` never set (pre-existing, found during audit) | Caller now sets `_signalingReady = true` right after `start`, so `_offerInitial()` (accepted-status path) and the incoming `ready` handler can run for the outgoing side (previously only the callee branch set it). Note: the caller does **not** send `ready` — `signal_bro_call` rejects a caller `ready` while `ringing`, so a throwing send would tear the call down. Negotiation is driven by the callee's `ready` (re-broadcast from `_refresh`) which now has `_signalingReady` true on the caller. | `call_screen.dart:208-220,242,787,810` |
| G10A (lost terminal write -> phantom call) | `_advanceQuietly` routes terminal actions through `CallSessionReconcile.applyTerminal`; on `deferred` it schedules `CallLifecycleSync.scheduleTerminal`, which retries online + on a 15s timer. `rejected`/`alreadyTerminal` entries are removed from the pending queue so the timer does not retry a non-retryable result. | `call_session_reconcile.dart`, `call_lifecycle.dart`; `call_screen.dart:944` |

New unit tests: `test/call_session_reconcile_test.dart` (6) and
`test/call_lifecycle_test.dart` (3) cover: applied/alreadyTerminal/deferred
reconciliation, bounded retry, empty-actor guard, `looksOpen`, duplicate-prompt
suppression, background-keeps-pending + foreground reconciliation, immediate
queue reconcile. Baseline `flutter analyze` clean (1 pre-existing unrelated
warning) + web `--release` build succeeds; 37 call-related tests pass.

**Not done in this branch (tracked as follow-up issues):**

* G7A native notification action buttons (Answer/Decline on Android). Requires
  FCM `notification.actions` in `push-new-message/delivery.ts` plus an
  `onDidReceiveNotificationResponse` handler wired to resolve the action --
  additive but deferred (build beyond client-only logic).
* G1A release-workflow engine flag: shipped CI/APK/PWA run P2P while local
  `.env.local` builds run LiveKit. Needs a decision on the intended production
  engine (do **not** silently switch).
* G3A/G3B deduplicating the two call screens into one engine-agnostic screen
  and reconciling the two state machines.
* G8C LiveKit `iceServers` override / TURN fallback for restricted networks.
* Device/emulator verification of background/locked call handling -- cannot be
  claimed from unit tests; documented as a hard limitation.
