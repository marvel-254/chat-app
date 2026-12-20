# BRO Call Architecture & Lifecycle

## Engine selection

```
                    ┌──────────────────────────────┐
                    │  build-time flag             │
                    │  USE_LIVEKIT                 │
                    └──────────────┬───────────────┘
                                   │
              ┌────────────────────┴────────────────────┐
              ▼                                           ▼
   USE_LIVEKIT=false (Default)                USE_LIVEKIT=true
   ┌────────────────────────────┐            ┌─────────────────────────────┐
   │ CallScreen (P2P WebRTC)    │            │ LiveKitCallScreen (SFU)     │
   │ flutter_webrtc             │            │ livekit_client              │
   │ ─ Direct P2P media         │            │ ─ Media via LiveKit SFU     │
   │ ─ Signaling: Supabase      │            │ ─ Token: livekit-token fn   │
   │   Realtime bro-call:<id>   │            │ ─ Quota: reserve/settle     │
   │ ─ ICE: call-turn (TURN/    │            │ ─ ICE: LiveKit default       │
   │   STUN) via edge fn        │            │                             │
   └────────────────────────────┘            └─────────────────────────────┘
   Released APK/PWA/CI ✔                      Local dev only (needs keys) ✔
```

Release artifacts (CI `ci.yml`, `pages.yml`, `build-apk.yml`) never set
`USE_LIVEKIT`, so the PWA and the production APK run the **P2P WebRTC** path.
Local `./scripts/build.sh` sources the git-ignored `.env.local`, which today
sets `USE_LIVEKIT` → local debug/dev builds run **LiveKit**. There is no
runtime auto-switch.

## Call session lifecycle (authoritative states)

DB `call_sessions.status` (single source of truth):

```
              start_bro_call
                    │
                    ▼
     ┌────────► ringing ──(callee accept)──► accepted ──(first connected)──► connected
     │            │  │                                                        │
     │            │  │   caller end ─► cancelled                              │
     │            │  ▼   callee reject ─► rejected                            │
     │            │  timeout/expiry ─► missed                                 │
     │            └─► busy (peer busy at start)   end ─► completed (if connected)
     │                                              fail ─► failed
     └─────────── expires via cron (bro-call-expiry)
```

Client `CallStatus` mirrors this exactly. `CallStateMachine` (CallPhase) is a
UI-facing projection with a bounded reconnect arc:

```
outgoing → ringing → accepted → connected ⇄ reconnecting (bounded) → ended/failed
incoming → ringing → accepted → connected ⇄ reconnecting (bounded) → ended/failed
```

## Signaling flow (P2P)

```
 Caller side                          Callee side
   ├─ start_bro_call (ringing)          ├─ poller/push sees ringing
   ├─ realtime subscribe                ├─ join /call (calleeId validated)
   ├─ ready (accepted later)            ├─ accept → accepted
   │                                    ├─ ready broadcast
   ├─ offer (on ready or status poll)   ├─ answer
   ├─ ice candidates ◄────────────────► ├─ ice candidates
   ├─ connected report ────────────────►
   └─ heartbeat / end / fail
```

Both endpoints also poll `Calls.advance('refresh')` every 2s as a
reconciliation fallback, so Realtime loss does not hang negotiation.

## Reconciliation on interrupted updates

A terminal action (`end`/`reject`/`fail`) may fail to reach the DB (offline,
timeout, JWT expiry). `CallSessionReconcile` retries a bounded number of times
and, if still deferred, `CallSessionLifecycle` queues it and reconciles on the
next timer tick or when the app returns foreground and `ConnectionMonitor`
reports online. If the row already moved to a terminal state (caller
cancelled / callee accepted), the authoritative record is returned and shown
instead of throwing.

## Duplicate-prompt suppression

`CallSessionLifecycle.beginPrompt(callId)` is the single gate used by both the
poller and the push open-handler. Only one UI prompt per call id can exist at a
time; on background all prompts are cleared, and on resume the poller decides
whether the call is still ringing. This prevents duplicate incoming-call
dialogs and duplicate answered sessions per device.
