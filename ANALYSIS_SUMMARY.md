# UI-Backend Holes, Bugs, and Performance Issues Analysis

## Executive Summary
This analysis identifies mismatches between UI screens and backend services, database/backend implementations without corresponding UI, and performance issues/bad practices in the BRO chat application. The findings are based on code review of the Flutter client, Supabase backend services, and database migrations.

---

## 1. UI WITHOUT ADEQUATE BACKEND SUPPORT

### a) Profile Visibility Columns Not Enforced
- **Issue:** `photo_visibility`, `status_visibility`, `about_visibility` columns exist on `profiles` table but are **not enforced** in `get_conversations_for_user`, `getProfile`, or `record_last_seen` functions
- **Location:** `lib/services/supabase.dart`
- **Impact:** User visibility preferences are stored but not respected when fetching data, potentially exposing content users marked as private
- **Reference:** Handoff doc issue #337 (non-blocking)

### b) `updateProfileDetails` Unconditionally Writes `default_message_expiry`
- **Issue:** The function unconditionally writes `default_message_expiry` to the database, so a **null value overwrites the stored default with `'0 seconds'`**
- **Location:** `lib/services/supabase.dart`, `updateProfileDetails` function (line 463)
- **Impact:** Users' message expiry preferences get reset unexpectedly when updating other profile fields
- **Root cause:** The `profileDetailsUpdatePayload` model always includes `default_message_expiry` in the updates map

### c) `delete_expired_messages()` Never Scheduled
- **Issue:** `pg_cron` extension is **not in any migration**, so expired message cleanup never runs automatically
- **Reference:** Handoff doc issue #336 (non-blocking)
- **Impact:** Database grows indefinitely with expired messages; no automated cleanup
- **Note:** Manual cleanup may be required periodically

### d) `last_seen` Recorded on App Resume Only
- **Issue:** User last seen status only updates when app comes to foreground, **not on cold start/launch**
- **Impact:** Inaccurate online/offline status detection; users appear offline after app launch until resume
- **Location:** Connection monitoring and presence logic

### e) No Settings UI for `read_receipts_enabled`/`default_message_expiry`
- **Issue:** These settings exist in database/profiles but **no UI to configure them**
- **Impact:** Users cannot control read receipts or message expiry behavior from the app settings
- **Location:** Settings screen and profile services

### f) `expires_at` Set with Client Clock (Skew Risk)
- **Issue:** Message expiry timestamps use **client clock** which can have time skew
- **Impact:** Messages may expire early or late depending on device time; potential for incorrect message expiry behavior
- **Location:** Message expiry logic in chat screen and services

### g) `watchMessages` Re-queries `message_reads` Per Snapshot via asyncMap
- **Issue:** Follower counts and message reads load **all follows instead of using `.count()`**
- **Location:** `lib/services/supabase.dart` - `watchMessages` function
- **Impact:** N+1 query problem; performance degrades with message volume and follower count
- **Fix needed:** Use `.count()` instead of loading all records

### h) `updateProfileDetails` Writes All Columns Including Nullable Ones
- **Issue:** Function can write **null values to columns** that may not accept them or have defaults
- **Location:** `lib/services/supabase.dart`
- **Impact:** Potential database errors or unexpected behavior when updating profile with partial data

---

## 2. BACKEND WITHOUT ADEQUATE UI SUPPORT

### a) `createStatus` Resilience Fallback
- **Issue:** `createStatus` has a **fallback retry without `image_description` column**, but the column only exists after migration `20261216000000_status_reactions.sql` is applied
- **Current state:** Migration **NOT deployed to production** (deploy gate disabled)
- **Impact:** Status posting works via fallback, but `image_description` column and `status_reactions` table not live in production
- **Migration:** `20261216000000_status_reactions.sql` adds `status_reactions` table + `image_description` column
- **Status:** 257 tests pass but backend schema not deployed

### b) `status_reactions` Table and `image_description` Column Not in Production
- **Migration:** `20261216000000_status_reactions.sql`
- **Current state:** Not applied to nyx production project
- **Impact:** Reactions will show error snippets; insights show empty data until migration deployed
- **Deployment gate:** `SUPABASE_PRODUCTION_DEPLOY_ENABLED` currently unset

### c) `pin_message` RPC Exists but Client-Side Guard Removed
- **Issue:** Server-side `pin_message` function verifies authentication, conversation membership, author ownership, and five-pin limit
- **Client side:** `Supa.setMessagePinned` **no longer accepts `conversationId` parameter**, so client-side 5-pin guard is skipped
- **Files:** `lib/services/supabase.dart`, `lib/screens/circles_screen.dart`
- **Impact:** Pin functionality works server-side but client cannot enforce the 5-pin limit locally
- **Note:** Previously, `conversationId` parameter was removed from cut back client-side guard

### d) `get_all_conversations_for_user` Function May Have Issues
- **Issue:** 5 database migrations were **never pushed to live Supabase project** (historical issue from v1.3.1)
- **Status:** Some fixes applied (created `converse_rows` view, rewrote functions) but state may be incomplete
- **Reference:** Handoff doc issue from v1.3.1 fix

### e) Voice Notes Implemented but May Have Gaps
- **Status:** Voice notes feature implemented in `lib/services/voice_note.dart`, `lib/services/voice_note_codec.dart`, etc.
- **Verification:** Tests pass, feature working
- **Note:** Feature exists but may have untested edge cases

---

## 3. PERFORMANCE ISSUES AND BAD PRACTICES

### a) `watchMessages` N+1 Query Problem
- **Issue:** Re-queries `message_reads` per snapshot via `asyncMap` instead of using efficient counting
- **Location:** `lib/services/supabase.dart`
- **Impact:** Performance degrades linearly with message count; excessive database queries
- **Recommendation:** Use `.count()` single query instead of loading all records

### b) Sentry `tracesSampleRate` Set to `1.0` for Local/Dev
- **Issue:** `tracesSampleRate` set to `1.0` (100%) for local/dev - **should be lowered to `0.1` for production**
- **File:** `lib/main.dart`
- **Impact:** Excessive Sentry data in production; inflated monitoring costs; noise in error reports
- **Fix:** Set to `0.1` (10%) for production, keep `1.0` only for development

### c) Auto-Updater Limitation - Crashes Before First Frame
- **Issue:** If app crashes before first frame, auto-updater **cannot run** (inherent limitation for sideloaded APKs)
- **File:** `lib/services/app_update.dart`
- **Impact:** Users cannot get updates if app has startup crashes
- **Note:** This is fundamental limitation; requires wrapper app or system-level installer

### d) Connection Monitoring Initialization Order
- **Issue:** App initializes **connection monitoring before Supabase auth stream**, may cause race conditions
- **File:** `lib/services/connection_monitor.dart`
- **Impact:** Potential offline/online state inconsistencies during early app startup
- **Recommendation:** Initialize auth stream first, then connection monitoring

### e) Multiple `supabase.dart` Backup Suggests Incomplete Refinement
- **Files:** `supabase.dart.bak`, `supabase.dart.fixed`, `supabase.dart.working`
- **Issue:** Multiple versions suggest **ongoing refinement** of the service, unclear which is current
- **Impact:** Potential for merge conflicts; confusion about which version to use
- **Recommendation:** Clean up backup files; document current version

### f) Friend Counts Load All Follows Instead of `.count()`
- **Issue:** Follower/following counts load **all follows instead of using `.count()`**
- **Location:** Various places in `lib/services/supabase.dart`
- **Impact:** Unnecessary data transfer; performance issues with large follower counts
- **Fix:** Use SQL `.count()` or single aggregate query

### g) Privacy Columns Stored But Not Enforced
- **Issue:** `photo_visibility`, `status_visibility`, `about_visibility` stored but **not enforced** in backend queries
- **Impact:** Privacy settings have no effect; all data visible regardless of user preferences
- **Fix:** Enforce these columns in RPC functions and queries

---

## 4. SPECIFIC SCREEN-BACKEND MISMATCHES (Historical Fixes)

### a) Navigation/Bottom Bar Tab Index Bug (FIXED)
- **Was:** `StatusScreen` highlighted Circles (index 1) instead of Status (index 2)
- **Fix:** Added explicit `alignment: Alignment.topLeft` to Stack widget in `lib/main.dart`
- **Status:** Resolved

### b) Circles Null Check Errors (FIXED)
- **BRO-8:** `circle.description!` force-unwrap replaced with `circle.description ?? ''`
- **BRO-9:** `_MembersList` now accepts `List<CircleMember>` instead of `List<dynamic>`
- **Status:** Resolved, analyzer reports 0 errors

### c) Profile-Picture Reads Now Use `visible_profiles` View
- **Fix:** Migration `20261119200000_restore_profile_write_privilege.sql` grants `SELECT (id)` only
- **Status:** Resolved; upload/sign/preview flow works correctly

### d) Voice Notes Implemented
- **Status:** Feature fully implemented and verified with passing tests

---

## 5. RECOMMENDED ACTION ITEMS

### High Priority:
1. **Fix `updateProfileDetails`** to conditionally include `default_message_expiry` only when not null
2. **Enforce privacy columns** (`photo_visibility`, `status_visibility`, `about_visibility`) in backend queries
3. **Deploy `20261216000000_status_reactions.sql`** migration to production (enable deploy gate)
4. **Fix `watchMessages`** to use `.count()` instead of loading all follows/reads
5. **Lower Sentry `tracesSampleRate`** to `0.1` for production

### Medium Priority:
6. **Add settings UI** for `read_receipts_enabled` and `default_message_expiry`
7. **Fix `last_seen`** to update on cold start, not just app resume
8. **Fix `expires_at`** to use server time instead of client clock
9. **Clean up `supabase.dart` backup files** and document current version
10. **Fix follower/following counts** to use `.count()` instead of loading all records

### Low Priority:
11. **Investigate connection monitoring initialization order** 
12. **Review and optimize `watchMessages`** asyncMap pattern
13. **Add missing UI configurations** for existing backend features
14. **Document which `supabase.dart` version is current**

---

## Conclusion
The analysis reveals several critical holes where backend functionality exists but isn't properly enforced or connected to the UI, as well as performance issues that need addressing. Key areas requiring immediate attention are the `updateProfileDetails` function, privacy column enforcement, and deploying the status reactions migration to production. The client code is generally well-structured with many historical fixes already applied, but the backend enforcement and some performance patterns need improvement.
