# Bro Social Connections Upgrade — Implementation Report

Branch: `feat/social-connections-upgrade`
Audit: `SOCIAL_CONNECTIONS_PHASE1_AUDIT.md`
Migration: `supabase/migrations/20270101000000_social_connections_upgrade.sql`

## Delivered changes

### Phase 1 — Audit
Full audit of existing followers/following UI, Supa service layer, profile screen,
suggestion UI, groups subsystem, RLS and migrations. Existing implementations were
preserved; no duplicate follower screen, groups service or suggestion system was added.

### Phase 2 — Followers & Following
- `Supa.setFollowing` now delegates to the atomic, server-authoritative
  `set_social_follow` RPC: privacy and blocks are decided on the server, follow +
  request + unfollow are single round trips, duplicate edges are ignored by PK.
- New shared `FollowButton` (`lib/widgets/follow_button.dart`) with correct
  `Follow / Follow back / Following / Requested` states, optimistic feedback,
  authoritative correction, rollback on error and reduce-motion-aware animation.
- Replaced the per-tile `Supa.isFollowing()` N+1 with one batched
  `get_connection_follow_states` RPC per page; added follow-back badges
  (`Follows you`, `Mutual`, `Requested`).
- Follower/following counts now refresh after approving a request and update on
  self-profile following toggles; request-tab search now actually reaches the RPC
  (`p_search`) and is server-filtered.
- Block enforcement added to `search_user_connections` / `count_user_connections`;
  reads of arbitrary follow edges are restricted by RLS, with explicit definer
  RPCs for legitimate profile browsing.

### Phase 3 — Mutual connections
- New `get_mutual_connections` / `count_mutual_connections` RPCs: intersection of
  people the viewer and the target follow, masked through `visible_profiles`,
  block-filtered both ways, with per-person `is_follower` / `is_following` flags.
- New `MutualConnectionsSection` widget: avatar stack, count, expandable sheet,
  relationship badges, profile navigation and inline follow actions.
- Wired into `user_profile_screen.dart` for non-self profiles only.

### Phase 4 — Shared groups
- New `get_shared_groups` / `count_shared_groups` RPCs. Only groups the viewer is
  already a member of are returned; no member lists, invites or non-shared groups
  are exposed. Member count is computed server-side (no member rows loaded).
- New `SharedGroupsSection` widget: group avatar, name, description, member count,
  "See all" sheet and authorized navigation to `/groups/:id`.
- Wired into the profile with contextual spacing; hidden when there is nothing to show.

### Phase 5 — Social profile experience
- Profile now shows Private account / Follows you badges, live counts, social
  sections in a clear hierarchy, and loads every independent lookup in parallel.
- Relationship failures degrade gracefully (profile still renders offline).

### Phase 6 — Social discovery
- Suggestions now exclude blocked users, already-followed users and pending
  requests at the database layer; `mutual_count` reports real mutual follows
  instead of `groups + follows`; "Follows you" category preserved.
- Misleading "End of suggestions" copy replaced.

### Phase 7 — UI/UX & motion
- Reused existing Bro motion tokens (`PressScale`, `FadeSlideIn`, `AnimatedSwitcher`,
  `reduceMotionOf`) — no new heavy animation packages or continuous effects.
- Theme-derived colors in new profile sections; dark-first Bro brand retained.

### Phase 8 — Database & security
- `is_private` exposed through `visible_profiles` (fixes unreachable private
  follow requests), indexes added on follow/request/block/group membership keys.
- Follow-edge write policies closed; all writes go through definer RPCs.
- New RPCs are caller-scoped via `auth.uid()`; no service-role credential in Dart.
- Suggestion wrappers keep their signatures; no RLS weakened.

### Phase 9 — Reliability & tests
- `test/social_connections_test.dart`: state parsing, labels, badges, count
  formatting, model decoding from RPC payloads.
- `test/social_sections_test.dart`: follow-state transitions (including failure
  rollback), mutual-connection sheet expansion/navigation, shared-group cards.

## Remaining issues / not yet done
1. Two **pre-existing** repo issues block a pristine `supabase db reset`:
   `20261201160000_discover_impression_dedup.sql` uses `now()` in a partial
   index predicate (non-immutable), and `20261230000000_notification_system_v3.sql`
   / `20261230000000_widen_status_media_mime_types.sql` share a timestamp.
   Both were patched only in a throwaway validation copy, never in this branch.
   They should be fixed in their own change.
2. `supabase db lint` reports pre-existing errors in unrelated functions
   (`link_circle_to_conversation`, `wake_bro_push`, `get_typing_channel_token`,
   `invite_to_circle`, `delete_attachment_if_exists`, `search_messages`); none
   are introduced by this migration.
3. Follow-request tab counts still derive from the loaded page length; a
   `count_follow_requests` RPC would make them exact for >30 requests.
4. Suggestion client still fetches one 20-item page per category; server offset
   support is unused (no "load more" control yet).
5. People search (`searchUsers`) still filters blocked users client-side only via
   `BlockReport.blockedIds()` paths; a server-side search RPC would close that gap.
6. Realtime subscription for live follower counts was intentionally not added
   (avoids N+1 subscriptions and unnecessary channel churn).

## Verification

Run on branch `feat/social-connections-upgrade` after the final edits:

| Gate | Result |
|---|---|
| `flutter test --no-pub test/social_connections_test.dart test/social_sections_test.dart` | **11/11 passed** |
| `flutter test --no-pub` (full suite) | **350/350 passed** |
| `flutter analyze --no-pub` | **0 issues in changed files**. 7 issues remain in `lib/screens/chat/chat_screen.dart` and `lib/ui/expression_picker.dart` — these are uncommitted changes owned by another agent on `main` and were deliberately not touched. |
| `flutter build web --no-pub` | **Blocked by another agent's in-flight code**: `lib/screens/chat/chat_screen.dart:2083/2084` — "A value of type 'String' can't be assigned to a variable of type 'int'". The same errors appear in `flutter analyze`; they are outside this change set. Re-run this gate once that file is fixed. |
| Supabase migration | **Validated with the Supabase CLI local stack** (`supabase start` + `supabase db reset --local` + `supabase db lint --local`): all migrations applied cleanly including the new one; `is_private` present in `visible_profiles`; all ten new/updated RPCs exist; behaviour and authorization SQL checks passed. Lint reports only pre-existing issues in unrelated functions. |

### Files changed
- `lib/services/social_connections.dart` (new)
- `lib/widgets/follow_button.dart` (new)
- `lib/widgets/social_sections.dart` (new)
- `lib/followers_following_screen.dart`
- `lib/screens/profile/user_profile_screen.dart`
- `lib/screens/chat/suggest_friends_screen.dart`
- `lib/services/supabase.dart`
- `supabase/migrations/20270101000000_social_connections_upgrade.sql` (new)
- `test/social_connections_test.dart`, `test/social_sections_test.dart` (new)
- `SOCIAL_CONNECTIONS_PHASE1_AUDIT.md`, this report (new)

No changes were made to `chat_screen.dart`, `expression_picker.dart`, pubspec,
groups service, or the suggestion UI beyond the single copy fix.
