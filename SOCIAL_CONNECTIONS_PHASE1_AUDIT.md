# Bro Social Connections Upgrade — Phase 1 Audit

Branch: `feat/social-connections-upgrade` (branched from `main` at `a698852`, preserving
all uncommitted in-flight work on `main`).

Audit date: 2026-12-20. Scope: followers, following, mutual connections, shared groups,
social discovery, profile relationship indicators, DB/security, reliability.

---

## 1. Existing implementation (do NOT duplicate)

| Capability | Location | State |
|---|---|---|
| Dedicated followers/following screen | `lib/followers_following_screen.dart` (1384 lines) | Exists: tabs (Followers/Following + Requests/Sent on own profile), search, 30-per-page lazy loading, skeletons, empty/error states, pull-to-refresh, responsive 2–4 pane desktop, keyboard nav, approve/deny/cancel follow requests |
| Follow service layer | `lib/services/supabase.dart:642–855` | `isFollowing`, `hasPendingFollowRequest`, `getFollowedUserIds`, `setFollowing`, approve/deny/cancel/removeFollower, incoming/outgoing request RPCs, connection counts, paginated `getFollowers/getFollowing` |
| Profile relationship UI | `lib/screens/profile/user_profile_screen.dart:32–488` | Followers/Following count chips + Follow/Following/Requested button + DM. No mutual/group sections |
| Social discovery UI | `lib/screens/chat/suggest_friends_screen.dart` | Category tabs (All/Mutual/Shared Groups/Followers), 20-per-category cache, reason labels, follow/close-friend actions, people search |
| Friend suggestion RPCs | `20261118000000`, `20261118010000`, `20261224010000` (last wins) | Signals: shared groups (count only), mutual follows, follows-you, close friends, DM-peer exclusion |
| Follow graph table | `user_follows` in `20261104000000_profile_privacy_presence.sql` | PK `(follower_id, followed_id)`, FK cascade, check self-follow |
| Private accounts / requests | `20261206000000_follow_privacy_model.sql` | `profiles.is_private`, `follow_requests` table + RLS, approve/deny/cancel/remove/check RPCs, incoming/outgoing list RPCs |
| Block/report | `20261113000000_bug_bounty_hardening.sql:121–154` | `blocked_users` table with RLS; enforced in messaging, calls, push, groups, status |
| Groups | `20261224000000_groups_replacement.sql` | `groups`, `group_members`, `group_invites`, `group_conversations`; member-only RLS via `is_group_member()`; `get_my_groups`, `get_group`, `get_group_members`, `get_conversations_for_user` |
| Motion/state primitives | `lib/ui/motion.dart`, `lib/ui/states.dart` | `PressScale`, `FadeSlideIn`, `AnimatedSlideItem`, `reduceMotionOf`, `BroSpinner`, `ListSkeleton`, `AppErrorState`, `OfflineBanner` |

Baseline `flutter analyze`: 3 pre-existing issues, all in other agents' uncommitted files
(`chat_screen.dart`, `expression_picker.dart`); no social files implicated.

---

## 2. Audit findings — defects and gaps

### CRITICAL

1. **Private-account follow requests are unreachable from the client.**
   `Profile.isPrivate` reads `is_private`, but `Supa.getProfile()` / `search_user_connections()`
   return `visible_profiles`, which does **not** expose `is_private`
   (`20261118180000_fix_feature_limitations.sql:129–242`). Raw `profiles` SELECT RLS is
   owner-only (`20261210073513_fix_performance_issues.sql:56–59`), so
   `Supa._fetchProfile()` (`supabase.dart:787–799`) returns `null` for any other user.
   → `setFollowing()` always treats targets as public and writes directly to `user_follows`.
   DB-side approval flow exists but can never be triggered.

2. **Client-side privacy check is not a security boundary.**
   `user_follows` insert policy `"Users manage own follows"` is
   `using/with check (follower_id = auth.uid())`, so any authenticated client can insert a
   follow edge to a private account, bypassing `follow_requests` entirely. `setFollowing()`
   checks `_fetchProfile()` first, which is trivially bypassed with a direct PostgREST call.
   The SELECT policy is `using (true)`, allowing full follow-graph enumeration.

3. **Blocked users are not filtered out of social reads.**
   `search_user_connections` / `count_user_connections` (`20261120170000`) and the
   friend-suggestion CTEs (`20261224010000`) never reference `blocked_users`. A blocked or
   blocking user still appears in follower lists, counts, suggestions and people search.

### HIGH

4. **No mutual-connections or shared-groups data for an arbitrary profile.** The only
   two-user helper, `get_mutual_connections_count(a,b)`, is revoked from all roles
   (`20261118010000...sql:3–4`) and counts circles/conversations, not the current group
   system. Suggestion RPCs return caller-scoped *counts* only, never group identity.
   No RPC returns shared groups between two users.

5. **Follow-back indicators absent.** Neither the follower list tiles nor the profile show
   "Follows you" / mutual relationship badges.

6. **Follow-state N+1.** `_FollowToggleButton._loadState()`
   (`followers_following_screen.dart:1319–1326`) issues one `isFollowing()` query per row
   (30 per page, more with lazy load). Profile `_load()` also fetches the two counts serially
   before the rest (`user_profile_screen.dart:75–77`).

7. **Follow counts go stale.** Follow/unfollow in a list tile only mutates the button's local
   state; follower/following chips and tab counts are not updated. Approving a request reloads
   the list but not `_loadCounts()`.

8. **Unfollow is not atomic.** `setFollowing` deletes from `follow_requests` and `user_follows`
   in two separate requests (`supabase.dart:704–716`); a failure between them leaves an
   inconsistent state.

9. **Request-tab search is dead.** `_incomingSearchQuery`/`_outgoingSearchQuery` are set by
   the UI but never passed to `get_incoming_follow_requests` / `get_outgoing_follow_requests`
   (RPCs have no search parameter).

### MEDIUM

10. **Suggestion quality**: already-followed users are still suggested; `mutual_count` in
    the final suggestion function is actually `groups + follows` (mislabeled); no client
    offset pagination although the server supports it, yet the footer says "End of
    suggestions"; stale `'From your circles'` icon case; several production `debugPrint`s.

11. **Security-definer wrappers**: `get_friend_suggestions*` are `security definer` around an
    invoker function over RLS-protected tables. No group names/IDs leak (counts and generic
    reason strings only), but RLS is bypassed during computation. Keep caller scoping keyed
    on `auth.uid()`.

12. **Groups are all private/invite-only by design** — there is no `is_private` column on
    `groups`; members may read name/description/avatar/member count via `get_group`. A shared-
    groups feature must only return groups the *viewer* is a member of and must never return
    member lists or non-shared groups.

13. **Deleted accounts**: FKs cascade follow edges, requests and group memberships; profiles
    disappear from `visible_profiles`, so lists naturally omit them. No explicit tombstone
    handling needed.

14. **Offline/slow network**: existing screens show error states with retry; no request
    dedup/cancellation on rapid search typing (300 ms debounce exists); no in-flight guard
    for concurrent approve/deny taps beyond the local `_busy` flag.

---

## 3. Implementation strategy (no duplicate systems)

- Keep the existing followers screen, groups service, suggestion screen and privacy model.
- Add one focused Supabase migration that: exposes `is_private` through `visible_profiles`;
  routes all follow writes through a single server-authoritative RPC; restricts follow-edge
  reads; adds block filtering and indexes; adds mutual-connection and shared-group RPCs;
  adds search to request RPCs; hardens suggestions.
- Add a small, testable Dart service (`lib/services/social_connections.dart`) and shared
  widgets rather than growing the monolithic `supabase.dart` further.
- Integrate Mutual connections + Shared groups into `user_profile_screen.dart` at the
  insertion point after the action buttons (guarded `if (!isMe)`).
- Replace the per-tile follow lookup with one batched follow-state RPC; wire count updates
  through callbacks; add follow-back badges and correct Requested state.
- Add Dart unit/widget tests for pure relationship logic and new UI sections; add a SQL
  test file for the new RPC authorization (runs in the existing Supabase test harness).

## 4. Definition of done per stage

`flutter analyze` clean for touched files, `flutter test` green, web build succeeds,
migrations verify, no regression in chat/calls/groups/profile.
