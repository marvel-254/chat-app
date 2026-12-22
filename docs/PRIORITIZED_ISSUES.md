# Prioritized GitHub Issues — BRO Calls Reliability & UX

Derived from `docs/BRO_CALLS_AUDIT.md`. Only the items landed in
`feat/call-reliability-ux` are done; everything below is proposed, ordered by
impact/effort. No auto-merge: each needs a reviewed PR and (for schema changes)
a production migration.

Legend: P0 = blocks real calls today; P1 = reliability/UX regressions; P2 = consistency/tech debt.

## P0 (fix before broad release)

1. **P2P caller never set `_signalingReady` (outgoing stall)**
   - Files: `lib/screens/call_screen.dart`
   - Impact: outgoing P2P calls could stall at "Calling…" until deadline when
     the callee's `ready` broadcast was lost; `_offerInitial()` could not run
     for the outgoing side. **Fixed in this branch** (caller sets
     `_signalingReady = true` after `start`; the caller does **not** send
     `ready` — that RPC is rejected while `ringing`, so a throwing send would
     tear the call down. Negotiation runs from the accepted-status path and the
     callee's `ready` broadcast, which now has the gate open on the caller).
   - Needs: on-device verify call connects on both P2P builds.

2. **Lost terminal write leaves phantom active call (G10A)**
   - Files: `lib/screens/call_screen.dart`, new `call_session_reconcile.dart`,
     new `call_lifecycle.dart`
   - Impact: a failed `end`/`reject` (offline/timeout) left the row
     `accepted/connected` until the 1-min cron; peer blocked ~60s from a new
     call ("Already in a call"). **Fixed** via bounded reconcile + retry-on-
     foreground/online.
   - Needs: verify retry behaviour on flaky network; add a metric for
     `reconcile_deferred`.

3. **ICE `disconnected` never recovered (G2D/G8A)**
   - Files: `lib/screens/call_screen.dart`
   - Impact: WiFi↔cellular / tunneled NAT `disconnected` hangs a call with no
     renegotiation (only `failed` was handled). **Fixed** by arming
     `_beginRecovery()` on `disconnected` once ever-connected.
   - Needs: real-device network-transition test (esp. Android background→foreground).

## P1 (reliability / UX regressions)

4. **Duplicate incoming prompts — poller-only dedupe (G11A/G11B)**
   - Files: `lib/services/incoming_call_poller.dart`, new `call_lifecycle.dart`
   - Impact: the poller can double-prompt on rapid polls. **Mitigated** in this
     branch via `beginPrompt/endPrompt`, **but push `_handlePush` is not gated
     and the registry is process-local (two devices can both prompt)**.
   - Needs: push/poller coordination (gate `_handlePush` too), two-device sim;
     verify the poller does not re-prompt after answer.

5. **No Answer/Decline notification actions (G7A)**
   - Files: `supabase/functions/push-new-message/delivery.ts`,
     `lib/services/push_notifications.dart`
   - Impact: incoming-call push only has "Open"; Android action buttons absent.
   - Plan: add FCM `notification.actions` (Answer/Decline) for `bro_calls`
     channel + `onDidReceiveNotificationResponse` in the app that resolves the
     action against `call_id` (accept/reject via `Calls.advance`). Additive,
     no schema change. Deferred here (build beyond client-only logic).

6. **LiveKit remote-leave / reconnect reconciliation (G2K/G2M)**
   - Files: `lib/screens/livekit_call_screen.dart`, `lib/services/livekit_call_policy.dart`
   - Impact: peer device crash treated as normal hangup, never reconciled;
     `RoomDisconnectedEvent` on reconnect can finish the call prematurely.
   - Needs: reconciliation of `ParticipantDisconnectedEvent` via DB status;
     gate finish on `DisconnectReason.clientInitiated`.

7. **TURN/ICE fallback for LiveKit (G2H/G8C)**
   - Files: `lib/screens/livekit_call_screen.dart` (RoomOptions), `livekit_calls.dart`
   - Impact: LiveKit has no `iceServers` override; restricted networks fail
     instead of falling back to TURN.
   - Needs: confirm LiveKit TURN provisioning; add iceServers + reconnect policy.

## P2 (consistency / tech debt)

8. **Deduplicate two call screens (G3A/G3B)**
   - Files: `lib/screens/call_screen.dart`, `lib/screens/livekit_call_screen.dart`
   - Impact: two implementations, divergent colors/logic; UI fixes applied twice.
   - Plan: extract shared ringing UI + state projection; keep engines separate
     only where transport differs. Higher risk — schedule after P0/P1 stable.

9. **Release workflow engine flag (G1A)**
   - Files: `.github/workflows/{ci.yml,pages.yml,build-apk.yml}`, `scripts/build.sh`
   - Impact: CI/APK/PWA build P2P while local builds may use LiveKit. Needs a
     **decision** on the intended production engine — do not silently switch.
   - Needs: product owner sign-off; if LiveKit is intended, pass defines in all
     workflows and verify token/quota path in staging.

10. **Duplicate missed-call push sources (G3E)**
    - Files: `supabase/migrations/20261120130000_push_delivery.sql`,
      `supabase/migrations/20261121020000_call_history.sql`
    - Impact: `bro_queue_push` + `dispatch_missed_call_push` can both emit a
      missed-call notification (dedupe by event tag may or may not cover).
    - Needs: audit delivery dedupe; likely add a stable dedupe key, not a schema rewrite.

11. **`call_audio.dart` stub / duplicated dialog colors (G3C/G3D)**
    - Files: `lib/services/call_audio.dart`, `lib/screens/call_screen.dart`,
      `lib/services/incoming_call_poller.dart`
    - Impact: stub `resumeRemoteVideoAudio` is a trap; incoming dialog copies
      hardcoded tints instead of shared theme.
    - Needs: implement/verify the web audio helper; extract shared call theme
      tokens (charcoal `#121318`, lime `#D4FF00`).

12. **No structured failure reporting for call lifecycle (G13)**
    - Files: `lib/screens/call_screen.dart`, `lib/services/call_media_failure.dart`
    - Impact: `_diagnostic` is debug-only; no production category/metric for
      signaling fails, ICE failures, reconcile deferred.
    - Needs: emit non-sensitive categories (no SDP/ids/credentials) to a
      structured sink; add `deferred`/`reconcile` metrics.

## Explicit non-goals / constraints honored
- Messaging untouched; call DB not rewritten (no new migrations in this branch);
  no production engine switch; no background-reliability claim without device
  testing; no auto-merge to main.
