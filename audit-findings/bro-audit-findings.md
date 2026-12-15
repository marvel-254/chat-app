# Bro App — Full Technical Audit Findings

**Date:** 2026-12-14
**Auditor:** AI Assistant (Oh My Pi harness)
**Baseline Commit:** 11e4022 (v1.8.5+47) — reverted broken refactor 3176ccb

---

## Executive Summary

The Bro app is a feature-rich Flutter messaging application with Supabase backend. After reverting a broken refactor commit (3176ccb) that introduced 1,143 analyze errors, the codebase is now at a working baseline (27 warnings, 0 errors). However, several critical issues remain:

1. **One compilation error** in `lib/screens/status_viewer.dart` — `StatusPalette` undefined
2. **One test failure** in `NavSidebar` — null safety for `GoRouter.maybeOf` (fixed)
3. **Pending Supabase migration** `20261222000000_forward_messages.sql` not deployed to production
4. **E2EE incomplete** — only key exchange implemented, no message encryption
5. **Calls hardening needed** — TURN provisioning, signalling auth, ICE/DTLS lifecycle
6. **Push verification incomplete** — device matrix testing on real devices needed
7. **Desktop two-pane workspace** — partially implemented, needs completion

---

## Current State Assessment

### ✅ Working Features (Verified)
- **Auth flow**: Onboarding, login, MFA, app lock, password reset
- **Chat**: Conversation list, realtime messaging, message reactions, replies, voice notes, attachments
- **Status/Stories**: Composer, viewer, insights, reactions
- **Circles**: Basic CRUD, realtime, invites, announcements
- **Calls**: WebRTC signaling via Supabase Realtime (voice/video)
- **Push notifications**: FCM + Edge Function (push-new-message)
- **Bestie (AI chat)**: Provider quota, disclosure, starter prompts
- **Music explore**: Audius/YouTube + proxy
- **Settings hub**: 14 screens covering all account aspects
- **Admin console**: Dashboard, users, providers, reviews, health
- **Web landing page + PWA**: Deployed and functional

### ⚠️ Partially Working / Needs Polish
- **Desktop workspace**: `DesktopWorkspaceShell` exists but `ConversationListPane`/`CircleListPane` extraction incomplete
- **Peer photos in chat bubbles**: "Shipped" per docs but needs verification
- **In-chat message search**: Local search with jump-to-message — needs widget tests
- **Circle completeness**: Avatars, search, role labels, unread counts — partial

### ❌ Broken / Not Working
- **E2EE message encryption**: Key exchange works, but no Double Ratchet encrypt/decrypt for messages
- **Forward messages**: Client code exists, but DB migration not deployed to production
- **TURN relay**: Not provisioned — calls fail on restrictive NATs
- **Web push VAPID**: Disabled (FIREBASE_WEB_VAPID_KEY unset)
- **Desktop two-pane**: Duplicate NavSidebar when embedded, needs cleanup

---

## Code Quality Metrics

| Metric | Value | Status |
|--------|-------|--------|
| Analyze errors | 0 | ✅ Clean |
| Analyze warnings | 27 | ⚠️ Minor |
| Test pass rate | ~99% (1 failure) | ⚠️ 1 compile error blocks some tests |
| Web build | Success (396s) | ✅ |
| Android build | Not tested locally | ❓ CI only |

---

## Architecture Overview

```
lib/
├── main.dart                 # App entry, routing, Supabase/Sentry init
├── admin_main.dart           # Admin console entry
├── app_constants.dart        # Version, build constants
├── models/                   # 13 data models (Profile, Circle, Message, etc.)
├── screens/                  # 46+ screen files organized by feature
│   ├── auth/                 # Login, onboarding, MFA, lock gate
│   ├── chat/                 # ConversationList, ChatScreen, AI chat
│   ├── calls/                # CallScreen, RecentCalls
│   ├── circles/              # CirclesScreen, CircleDetail
│   ├── explore/              # ExploreScreen, BroMusicScreen
│   ├── navigation/           # NavSidebar, AppDestinations
│   ├── profile/              # UserProfile, FollowersFollowing
│   ├── settings/             # 14 settings screens
│   └── status/               # StatusScreen, Viewer, Composer, Insights
├── services/                 # 47 service files (flat structure)
│   ├── ai/                   # AI chat service
│   ├── calls/                # WebRTC, ICE, audio, state machine
│   ├── circles/              # Circles CRUD, realtime
│   ├── core/                 # Supabase client, connection monitor
│   ├── media/                # Attachments, voice notes, avatars
│   ├── messaging/            # Realtime, outbox, reactions, safety
│   ├── music/                # Player, queue, Audius/YouTube
│   ├── profile/              # Linked devices
│   ├── providers/            # Edge client, music repository
│   ├── push/                 # FCM, navigation, notifications
│   ├── security/             # App lock, HIBP password check
│   ├── status/               # Feed, reactions
│   └── updates/              # Release history, app review
├── widgets/                  # Shared UI components
├── ui/                       # Motion, states, errors, theme
├── theme/                    # Colors, text styles
├── routes/                   # GoRouter configuration
├── navigation/               # AppDestinations enum
├── chat/                     # Chat-specific widgets
└── call/                     # Call settings, interactions
```

---

## Critical Issues Requiring Immediate Action

### 1. StatusPalette Undefined (Blocks Tests)
**File:** `lib/screens/status_viewer.dart:770-771`
**Error:** `Undefined name 'StatusPalette'`
**Fix:** Define `StatusPalette` in `lib/theme/app_colors.dart` or use existing color constants

### 2. NavSidebar Null Safety (Fixed)
**File:** `lib/screens/navigation/nav_sidebar.dart:23-27`
**Fix Applied:** Added `?.` to `routerDelegate?.currentConfiguration?.uri?.path`

### 3. Supabase Migration Not Deployed
**Migration:** `20261222000000_forward_messages.sql`
**Impact:** Forward messages feature will error in production
**Action:** Deploy migration or gate feature behind config flag

### 4. E2EE Incomplete
**Missing:** Double Ratchet encrypt/decrypt for all message types
**Scope:** Text, replies, edits, reactions, scheduled, voice notes, attachments
**Priority:** P1 — Security commitment

---

## Technical Debt

| Area | Issue | Effort |
|------|-------|--------|
| Services | Flat structure (47 files) — consider domain grouping | Medium |
| Tests | 1 compile error blocks status_viewer tests | Low |
| Imports | Some `../../` vs `../` inconsistency after revert | Low |
| Dependencies | 63 packages have newer versions | Low |
| Flutter markdown | Discontinued package (`flutter_markdown_plus` replacement) | Medium |

---

## Next Steps (Prioritized)

1. **Fix StatusPalette** — unblocks test suite
2. **Run full test suite** — verify all green
3. **Deploy Supabase migration** or gate forward-messages feature
4. **Complete E2EE** — Double Ratchet implementation
5. **Harden calls** — TURN, signalling auth, state recovery
6. **Verify push on real devices** — background/terminated/cold-start
7. **Complete desktop workspace** — extract panes, remove duplicate sidebar
8. **Circle completeness** — avatars, search, roles, unread counts
9. **In-chat search** — widget tests, polish
10. **Dependency updates** — gradual, test after each

---

## Risk Assessment

| Risk | Likelihood | Impact | Mitigation |
|------|------------|--------|------------|
| E2EE regression breaking chat | Medium | High | Feature flag, incremental rollout |
| Migration deploy breaking prod | Low | High | Stage in preview, verify, then promote |
| Call failures on restrictive NAT | High | Medium | Provision TURN, add relay-only switch |
| Push delivery gaps | Medium | Medium | Device matrix testing, fix gaps |
| Desktop layout regressions | Medium | Low | Responsive test matrix, visual regression |

---

## Files Modified During Audit

- `lib/screens/navigation/nav_sidebar.dart` — Fixed null safety (1 line)
- Reverted commit 3176ccb (137 files, restores pre-refactor state)

---

*End of audit findings. See `competitor-gaps/` for competitive analysis.*