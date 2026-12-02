# `.scratch/` — Verification & Fix Artifacts

This directory contains the working evidence from the end-to-end bug-fix and verification cycle (commits `f06e8af` → `dc39277`).

## Contents

### Verification Reports (this cycle)
- `verify_auth_summary.md` — Auth flow (signup + login) verification. 23/23 targeted tests + 229 full suite pass.
- `verify_chat_summary.md` — Chat/messaging flow (send/receive, realtime, H1/M1/L2) verification. All 229 tests pass.
- `verify_calls_summary.md` — Calls flow (outgoing/incoming, WebRTC + TURN, cleanup) verification. All 229 tests pass.

### Fix Agent Summaries (prior)
- `fix_security_summary.md` — 8 security fixes (H2–H6, M2, L3, L7).
- `fix_messaging_summary.md` — 4 messaging fixes (H1, M1, M4, L2).
- `fix_ui_calls_summary.md` — 4 calls fixes (M6, M7, L5, L6).
- `fix_sentry_summary.md` — Sentry CLI triage results.

### Supporting Evidence
- `sentry_review.md` — Detailed Sentry issue triage (BRO-1E/1A/12, BRO-11, BRO-9, BRO-13, BRO-Q, BRO-5).
- `backend_report.md`, `security_report.md`, `messaging_report.md`, `ui_calls_report.md` — Initial deep-dive reports from the three fix agents.

## Status
- All CI green on `dc39277` (Supabase CI/CD, CI Checks matrix, Deploy Pages, CodeQL).
- All 229 Flutter tests pass.
- `flutter analyze` clean.
- Core flows verified: **Auth ✅  •  Chat ✅  •  Calls ✅**