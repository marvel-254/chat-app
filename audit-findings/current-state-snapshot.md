# Bro App — Current State Snapshot

**Date:** 2026-12-14
**Commit:** 7de3b08 (revert of 3176ccb)
**Branch:** main

---

## Verification Results

| Check | Command | Result | Notes |
|-------|---------|--------|-------|
| Analyze | `flutter analyze` | ✅ 27 issues (0 errors) | All warnings/infos |
| Tests | `flutter test` | ⚠️ 1 failure + 1 compile error | See below |
| Web build | `./scripts/build.sh web` | ✅ Success (396s) | Wasm dry run OK |
| Android build | CI only | ❓ Not tested locally | No Android SDK |

---

## Test Suite Status

**Total tests:** ~304
**Passing:** ~302
**Failing:** 1 (NavSidebar — FIXED, needs re-run)
**Compile error:** 1 (StatusPalette undefined in status_viewer.dart)

### Failing Test Details

**Test:** `test/sentry_fixes_test.dart` — "NavSidebar builds without a GoRouterState ancestor"
**Root cause:** `GoRouter.maybeOf(context)?.routerDelegate.currentConfiguration.uri.path` — the `?.` only applied to `maybeOf`, not the full chain
**Fix applied:** Added `?.` to `routerDelegate?.currentConfiguration?.uri?.path`
**Status:** Fixed, needs verification run

### Compile Error Details

**File:** `lib/screens/status_viewer.dart:770-771`
**Error:** `Undefined name 'StatusPalette'`
**Root cause:** `StatusPalette` class referenced but not defined in `lib/theme/app_colors.dart`
**Impact:** Blocks `status_viewer_test.dart` compilation
**Fix needed:** Define `StatusPalette` in theme or use existing color constants

---

## Git State

```
$ git log --oneline -5
7de3b08 Revert "refactor: organise lib/ into domain subfolders"
3176ccb refactor: organise lib/ into domain subfolders  ← BROKEN, reverted
11e4022 feat(bestie): record provider/quota RPC wrappers and raise reasoning output budget
3908157 feat(bestie): wire up AI provider, quota, disclosure and starter prompts
4ee42d3 refactor: extract incoming call polling into IncomingCallPoller service
```

**Working tree:** Clean (only audit-findings/ added)

---

## Supabase State

### Migrations Applied (in repo)
- `20261022000000_initial_schema.sql`
- `20261211000000_add_testimonial_read_policy.sql`
- `20261211060000_add_user_call_settings.sql`
- `20261213000000_bestie_provider_wrappers.sql`
- `20261215120000_fix_message_expiry_trigger.sql`
- `20261215130000_fix_converse_rows_photo_visibility.sql`
- `20261215140000_cleanup_attachments_on_delete_expiry.sql`
- `20261216000000_status_reactions.sql`
- `20261217000000_status_media_types.sql`
- `20261220000000_polls.sql`
- `20261221000000_message_search.sql`
- `20261222000000_forward_messages.sql` ← **NOT DEPLOYED**

### Deploy Gate
- `SUPABASE_PRODUCTION_DEPLOY_ENABLED` is **OFF**
- Migration `20261222000000_forward_messages.sql` will NOT auto-deploy
- Client code references `forward_from_id` column — will error in prod

---

## Feature Status Matrix

| Feature | Status | Notes |
|---------|--------|-------|
| Auth (login, MFA, lock) | ✅ Working | 13 tests pass |
| Chat (list, realtime, reactions) | ✅ Working | Core feature |
| Status/Stories | ⚠️ Compile error | StatusPalette blocks tests |
| Circles | ✅ Working | Basic CRUD + realtime |
| Calls (1:1 voice/video) | ✅ Working | WebRTC via Supabase Realtime |
| Push notifications | ✅ Working | FCM + Edge Function |
| Bestie (AI chat) | ✅ Working | Quota, disclosure, prompts |
| Music explore | ✅ Working | Audius/YouTube + proxy |
| Settings (14 screens) | ✅ Working | All present |
| Admin console | ✅ Working | Dashboard, users, providers |
| Web landing + PWA | ✅ Working | Deployed |
| Forward messages | ⚠️ Client only | Migration not deployed |
| E2EE | ❌ Incomplete | Key exchange only |
| Group calls | ❌ Missing | 1:1 only |
| TURN relay | ❌ Missing | Calls fail on NAT |
| iOS | ❌ Missing | Android + Web only |
| Desktop workspace | ⚠️ Partial | Duplicate sidebar |
| In-chat search | ⚠️ Untested | No widget tests |
| Peer photos in bubbles | ⚠️ Unverified | "Shipped" per docs |

---

## Environment

- **Flutter SDK:** `/home/marvel/flutter_sdk/bin/flutter`
- **Dart SDK:** ^3.5.0
- **App version:** 1.8.5+47
- **Platforms:** Android, Web (PWA)
- **Backend:** Supabase (Postgres, Realtime, Edge Functions, Storage)
- **Push:** Firebase Cloud Messaging
- **Monitoring:** Sentry
- **CI:** GitHub Actions (analyze, test, web, android, CodeQL, Pages)

---

## Immediate Next Actions

1. Fix `StatusPalette` in `lib/theme/app_colors.dart`
2. Re-run full test suite to verify NavSidebar fix
3. Deploy `20261222000000_forward_messages.sql` or gate feature
4. Begin Phase 1 (E2EE + TURN) per action plan

---

*Snapshot captured during audit. Update after each phase.*