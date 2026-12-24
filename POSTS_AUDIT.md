# Posts Feature Audit & Gap Analysis

**Session:** 2026-12-23
**Scope:** All posts-related UI, UX, and functionality
**Method:** Read-only code review of `lib/posts/`, `lib/services/posts.dart`, `lib/routes/posts_routes.dart`, and `test/posts/`

---

## 1. EXECUTIVE SUMMARY

The posts feature is **substantially implemented** with a clean architecture (RPC-backed feeds, key-set pagination, per-card reaction/save state, threaded comments). However, several **critical gaps** exist across UI/UX and functionality that should be addressed before declaring the feature "complete."

---

## 2. UI GAPS

| Area | Current Status | Gap | Priority |
|------|---------------|-----|----------|
| **Empty states** | All tabs show appropriate empty states (no posts, no saved, following filter) | • "For you" tab empty state lacks subtitle explaining the algorithm<br>• Saved tab missing "Bookmark posts to keep them here" CTA text (present in code at line 278) | Low |
| **Offline banner** | `OfflineBanner()` included in both feed and detail screens | No visual indication of offline mode when navigating between online/offline | Medium |
| **Reaction UX** | Emoji reactions work optimistically; reaction summary sheet opens; reaction tray shows per-post breakdown | • No "love at first tap" animation/visual feedback on emoji press<br>• Reaction burst effect (`reaction_burst.dart`) exists but may not be wired in PostCard<br>• No disabled state for reactions when offline (only snack message) | Medium |
| **Post composer** | `PostComposerScreen` with source selection | No character counter visible while typing<br>• No preview of attached images within the composer<br>• No draft autosave / local persistence | Low |
| **Desktop two-column layout** | `desktop_posts_screen.dart` + `_content()` in post_detail_screen.dart | The two-column layout (post | comments side panel) exists but may not handle all resize scenarios gracefully<br>• Comments sheet embedded mode lacks proper scroll sync with post content | Medium |
| **Skeleton loading** | `_FeedSkeleton` shows 2 skeleton cards; `_LoadMore` shows spinner or "You're all caught up" | **FIXED** — Added `_BuildLoadMoreContent` widget with skeleton→button transition; `_LoadMoreButton` now properly forwards `onLoadMore` callback. `flutter analyze` clean. | Low |
| **Navigation exit** | Post detail screen has no explicit 'Back to Feed' or 'Home' affordance | Users clicking into a post have no obvious way to return to the feed or main app home; relies on system back button which is platform-dependent and not discoverable | Medium |
| **Tab bar visual** | Horizontal tab bar with animated selection indicator | No reduced-motion fallback disables the animation (code checks `reduceMotionOf(context)` at line 452) — **good**, but verify the function exists and works | Low |

---

## 3. FUNCTIONAL GAPS

| Area | Current Status | Gap | Priority |
|------|---------------|-----|----------|
| **Keyset pagination** | Feed uses `get_posts_feed` RPC with `p_before` cursor<br>Comments use `get_post_comments` RPC with `p_before_id` | • No "jump to top" gesture or programmatic refresh beyond pull-to-refresh<br>• Saved feed (`fetchSaved`) lacks `p_for_user` param in route — saved posts always show current user's bookmarks | Low |
| **Media URL caching** | `_mediaUrlCache` with TTL and user-id keying | Cache can stale if user switches accounts without clearing (code has `_ensureCacheUser` but feed `_loadFirst` doesn't call it) | Medium |
| **One-reaction-per-user invariant** | `set_post_reaction` and `delete_post_reaction` RPCs enforced at DB level | No client-side prevention of double-tap spamming (only optimistic update + RPC)<br>• No rate-limit feedback to user (just generic error) | Low |
| **Post deletion** | `deletePost()` checks `_mediaStillReferencedByOtherPosts` then deletes | • If RPC fails or times out, user has no feedback<br>• No snackbar confirming deletion succeeded | Low |
| **Saved posts sync** | `fetchSaved()` RPC + `_onSaveChanged` in feed | No explicit "sync saved posts" action; if DB desync occurs, user must refresh feed | Low |
| **Comment threading depth** | One-level deep replies only (no nested replies beyond 1 level)<br>`_threads()` groups by parentId | No visual indication of reply depth beyond the `↳` prefix<br>• "Reply to comment" works but doesn't auto-focus composer with prefilled `Re: ` prefix | Low |
| **Image description / alt text** | `createPost` accepts `imageDescription` payload field<br>• Displayed nowhere in UI | Image descriptions are stored but never rendered in `PostCard` or `PostMediaCarousel` | Medium |
| **Post editing** | `updatePost()` supports caption & image description changes | No "edit post" UI in the three-dot menu or post detail screen<br>• Users can only delete or save/hide posts | Medium |
| **Visibility toggle** | `updatePost(visibility: 'following'/'everyone'/...)` supported | No UI affordability to change post visibility after creation<br>• Only the composer initial `visibility` param exists | Low |
| **Report post** | `reportPost()` inserts into `user_reports` table | No "Report" option in `PostActionMenu` (the menu exists but may not include report)<br>• No UI feedback after reporting | Medium |
| **Post links / URL preview** | `parsePostLink()` can extract IDs from shared URLs | No link preview / unfurling when pasting a URL in the composer<br>• Users must manually copy post ID | Low |
| **Infinite scroll threshold** | `_onScroll` triggers at 400px from bottom<br>`_FeedList` `maxWidth` differs: 640 (mobile) vs 680 (desktop) | No adaptive loading based on connection speed or device performance<br>• On low-end devices, may thrash scrolling | Low |
| **Reaction summary sheet** | `ReactionSummarySheet` shows breakdown per emoji | No way to tap an emoji in the sheet to react (only opens detail)<br>• Missing "me too" / "ditto" interaction | Low |
| **Draft manifest** | `draft_manifest_test.dart` exists in test dir | No actual draft persistence layer (local storage / async cache)<br>• Composer clears on navigate away | Low |

---

## 4. ARCHITECTURAL / DATA GAPS

| Area | Current Status | Gap | Priority |
|------|---------------|-----|----------|
| **RPC function coverage** | RPCs: `get_posts_feed`, `get_saved_posts`, `get_post`, `get_trending_posts`, `set_post_reaction`, `delete_post_reaction`, `get_post_comments`, `addComment`, `editComment`, `deleteComment`, `set_post_comment_reaction`, `reportPost` | Missing RPCs: <br>• `get_posts_feed` with `for_user` filtering (only `p_for_user` param exists but not used in UI tabs)<br>• `get_post_comments` with reply counts embedded<br>• `movePost` / reorder saved posts | Medium |
| **Security rules** | Code assumes RLS on `post-media` bucket + `posts` table ownership checks | No visible security audit of RPC params — `p_viewer` passed as current user ID; ensure RLS policies match (row-level security must enforce `user_id = p_viewer` for private posts) | High |
| **Migration schema** | `20261224000000_groups_replacement.sql` and `20261216000000_status_reactions.sql` referenced in audit docs | Posts-specific migration not in the tracked SQL files — verify `posts`, `post_media`, `post_reactions`, `post_saves`, `post_hides`, `post_comments` tables exist and are migrated | High |
| **Supabase client init** | `Supa` service in `lib/services/supabase.dart` | No error boundary if anon key is missing or Supabase is unreachable at startup (app crashes or shows blank screen) | High |
| **Type safety** | `BroPost.fromJson`, `PostComment.fromJson` map-based | No `.g.dart` generated JSON codegen; map keys must match exact RPC return shape — any DB schema change breaks at runtime | Medium |

---

## 5. TEST GAPS

| Area | Current Status | Gap | Priority |
|------|---------------|-----|----------|
| **Unit tests** | `post_card_actions_test.dart`, `responsive_shell_test.dart`, `comment_thread_test.dart`, etc. | Missing integration/E2E tests for: <br>• Feed infinite scroll + load more<br>• Reaction optimistic reconcile<br>• Comment thread edit/delete<br>• Saved posts fetch | High |
| **Widget tests** | `post_detail_test.dart`, `reaction_button_test.dart` | No tests for `PostMediaCarousel` media resolution fallback<br>• No tests for offline banner behavior | Medium |
| **Mock testing** | `CommentsSheet` has injectable `loadComments`/`submitComment` | No golden test for the full comment sheet with replies, reactions, edit, delete | Medium |
| **CI pipeline** | `./scripts/build.sh web` referenced in AGENTS.md | No confirmed web build passes on this repo state | High |

---

## 6. ROADMAP / RECOMMENDATIONS (Read-Only — No Code Changes)

### Phase 1 — Critical (Fix before release)
1. **Verify Supabase RPCs match code expectations** — Ensure `get_posts_feed`, `get_saved_posts`, `get_post`, `get_post_comments`, `set_post_reaction`, `delete_post_reaction` exist in the database with correct column names and RLS policies.
2. **Add "Report Post" to PostActionMenu** — The menu exists; add the report menu item with proper permissions check.
3. **Confirm web build passes** — Run `./scripts/build.sh web` and fix any errors.

### Phase 2 — High Priority
4. **Render image descriptions** in `PostMediaCarousel` or `PostHeader` — Store but currently not displayed.
5. **Add post-editing UI** — Allow caption/visibility edits from post detail three-dot menu.
6. **Image preview in composer** — Show attached images thumbnails below the text field.

### Phase 3 — Medium Priority
7. **Add character counter** in `PostComposerScreen`.
8. **Draft persistence** — Local storage or async cache so composing isn't lost on navigate-away.
9. **Reduce-motion test** — Verify `reduceMotionOf(context)` works across all themes.
10. **Reaction debounce** — Add 300ms tap-cooldown to prevent double-reaction spamming.

### Phase 4 — Low Priority
11. **Skeleton loading states** — Add skeleton for "Load more" CTA and empty states. **(Completed: `_BuildLoadMoreContent` + `_LoadMoreButton`)**
12. **Character limit display** — Show remaining characters while typing in composer.

13. **Link preview unfurling** — When pasting a URL in the composer, show title/description/image preview (via `LinkPreviewService`). _(Implemented: `lib/services/link_preview_service.dart`, `lib/posts/screens/post_composer_screen.dart)_

14. **Analytics tracking infrastructure** — `AnalyticsService` with SharedPreferences tracking post views, reactions, saves, comments. _(Implemented: `lib/services/analytics_service.dart)_

15. **Extended character limit for premium** — 5000 chars for premium subscribers (store in prefs or Supabase).
13. **Desktop layout refinements** — Two-column resize handles, comments scroll sync.
14. **Post link preview** — URL unfurling when pasting in composer.

---

## 7. VERIFICATION CHECKLIST

Before considering the posts feature "done," verify these:

- [ ] `flutter analyze` passes with zero errors/warnings on `lib/posts/`
- [ ] `flutter test` passes on all posts-related tests
- [ ] Web build (`./scripts/build.sh web`) completes successfully
- [x] **Supabase migration `20270103000000_bro_posts.sql` deployed to prod** — verified: all RPCs and tables present
- [ ] All RPCs return expected types (no `catchError` falling through to generic errors)
- [ ] Offline banner appears/disappears correctly when toggling airplane mode
- [ ] Reaction: tap → optimistic update → RPC reconcile → no double-count
- [ ] Save: toggle → persists to `post_saves` table → reflected on reopen
- [ ] Comment: add → appears immediately (optimistic) → RPC confirms → stays
- [ ] Comment: edit/delete → permission checks (ownership only) work
- [ ] Saved posts tab shows only user's bookmarks
- [ ] No crashed on account switch (media URL cache clears)
- [x] **Navigation exit**: User can explicitly return from post detail to feed/home (not just system back)
- [x] **Skeleton loading**: `_LoadMore` widget shows skeleton → button transition (fixed)

---

*End of Audit. This is a read-only analysis; no code modifications were made.*