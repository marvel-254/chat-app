# FIX CAMPAIGN TRACKER

| Bug | Severity | Agent | File(s) | Status |
|-----|----------|-------|---------|--------|
| C1 _storageHeaders null deref | CRITICAL | explore_security | lib/services/supabase.dart:29-30 | 🔄 |
| C2 AiChat notifyListeners after dispose | CRITICAL | explore_ui_calls | ai_chat_controller.dart | 🔄 |
| H1 read receipts stale | HIGH | explore_messaging | supabase.dart:1410 | 🔄 |
| H2 AppLock legacy hash TOCTOU | HIGH | explore_security | app_lock.dart | 🔄 |
| H3 R2 cross-uploader read | HIGH | explore_security | cloudflare/storage/src/index.js | 🔄 |
| H4 MFA challenge race | HIGH | explore_security | supabase.dart/mfa_challenge_screen | 🔄 |
| H5 SECURITY DEFINER search_path | HIGH | explore_security | profile_creation_trigger.sql | 🔄 |
| H6 scheduled dispatch rate bypass | MEDIUM | explore_security | scheduled_message_dispatch.sql | 🔄 |
| M1 hide-for-me no refresh | MEDIUM | explore_messaging | supabase.dart:1592 | 🔄 |
| M2 client-only rate limit | MEDIUM | explore_security | message_safety.dart | 🔄 |
| M3 unread divider stale | LOW/MED | explore_messaging | chat_screen.dart:553 | 🔄 |
| M4 typing broadcast race | LOW | explore_messaging | supabase.dart:1797 | 🔄 |
| M5 outbox non-positive expiry | LOW | explore_messaging | chat_screen.dart:142 | 🔄 |
| M6 CallScreen untracked timer | MEDIUM | explore_ui_calls | call_screen.dart:1464 | 🔄 |
| M7 incoming dialog under lock | MEDIUM | explore_ui_calls | main.dart | 🔄 |
| L1 reaction PK mismatch | INFO | explore_messaging | reactions.dart:57 | 🔄 |
| L2 watchError kills stream | INFO | explore_messaging | supabase.dart:1354 | 🔄 |
| L3 avatar cleanup policy mismatch | LOW | explore_security | allow_own_avatar_cleanup.sql | 🔄 |
| L4 music double-play | MEDIUM | explore_ui_calls | music_player_controller.dart | 🔄 |
| L5 call _finish double-invoke | LOW | explore_ui_calls | call_screen.dart | 🔄 |
| L6 camera stream leak | LOW | explore_ui_calls | call_screen.dart | 🔄 |
| L7 _selfTyping / discover resume | LOW | both | chat_screen.dart:578, bro_discover_screen.dart | 🔄 |
| S1 Sentry review | — | fix_sentry | .scratch/sentry_review.md | 🔄 |

**CI gates (must pass before push):** flutter analyze · flutter test · ./scripts/build.sh web · flutter build apk --debug · supabase.yml (node pglite tests, deno check) · cloudflare index.test.mjs

**Uncommitted baseline:** supabase/migrations/20261201160000_discover_impression_dedup.sql (pre-existing dirty, do not touch)
