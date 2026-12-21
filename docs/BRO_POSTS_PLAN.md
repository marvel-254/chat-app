# BRO Posts — Implementation Plan & Contracts

Branch: `feat/bro-posts` (isolated worktree: `.worktrees/posts`), based on `main`.
Scope: image-first social Posts MVP — feed, animated emoji reactions, comments,
create-post, profile grid — plus Android & desktop/web responsive adaptation.

## Ground rules (from AGENTS.md)
- Work only in the isolated worktree. No destructive git (`checkout`/`reset`/
  `stash`/`clean`/`restore`).
- Do **not** edit `lib/main.dart`, `pubspec.yaml`, `lib/services/supabase.dart`,
  `lib/services/social_connections.dart`, `lib/theme/app_colors.dart`, or any
  existing chat/status/profile file. New routes register through a new route
  seam (`lib/routes/posts_routes.dart`) and new services through new files.
- If a change is required outside these files, report it as a blocker instead
  of making the edit.
- Verify with `flutter analyze`, owned `flutter test`s, then a web build.

## Design system (reuse, do not redefine)
- Dark-first volt design system: `app_colors.P` (bg/surface/volt/muted/border).
- Typography: `Space Grotesk` (700/600/500 weights), `AppText` tokens.
- Motion: `ui/motion.dart` — `MotionTokens.spring` (mass 1, stiff 220, damp 18),
  `PressScale`, `reduceMotionOf(context)` (MediaQuery `disableAnimations`).
- States: `ui/states.dart` — `BroSpinner`, `AppEmptyState`, `AppErrorState`,
  `AppLoader`, `OfflineBanner`.
- Images: `widgets/cached_image.dart` `CachedImage`/`cachedImageProvider`.
- Navigation: `ResponsiveAppShell` (compact/tablet/desktop tiers),
  `HomeNavBar` (mobile bottom dock), `NavSidebar` (desktop rail). Reused as-is.
- Avatars: `screens/chat/widgets/avatar.dart` `Avatar` (with digital config).
- Follow: `widgets/follow_button.dart` `FollowButton` (server-authoritative).
- Errors: `ui/errors.dart` `friendlyErrorMessage`.
- Connectivity: `ConnectionMonitor.isOnline` (offline interaction states).

## Backend contracts (Supabase)
New tables (migration `supabase/migrations/20270102000000_bro_posts.sql`):

### `posts` (user-generated image posts)
| column | type | notes |
|---|---|---|
| id | uuid pk default gen_random_uuid() | |
| user_id | uuid fk auth.users | on delete cascade |
| caption | text | nullable, max ~2200 |
| image_description | text | nullable, alt text |
| media | jsonb not null | ordered array of `{path,width,height}` objects |
| visibility | text default 'everyone' | everyone/followers/close_friends/only_me |
| created_at | timestamptz default now() | index desc for feed |
| updated_at | timestamptz default now() | |

Indexes: `(created_at desc)`, `(user_id, created_at desc)`.
RLS: INSERT own; SELECT visible (public+everyone, followers for followers-only,
owner only_me — enforced by helper predicate on `user_follows`); UPDATE/DELETE own.
Realtime: add to `supabase_realtime` only if feeds use streams (feed uses
pagination+fresh fetch, so not required — but add for optional live refresh).

### `post_reactions`
| column | type | notes |
|---|---|---|
| id | uuid pk | |
| post_id | uuid fk posts | on delete cascade |
| user_id | uuid fk auth.users | on delete cascade |
| emoji | text | CHECK in reaction set |
| created_at | timestamptz default now() | |
| unique (post_id, user_id) | | one reaction per user per post |

Indexes: `(post_id)`, `(user_id)`.
RLS: SELECT authenticated (anyone who can view post views reactions);
INSERT own if can view post; DELETE own; UPDATE own (reacting). Realtime: no.

### `post_comments`
| column | type | notes |
|---|---|---|
| id | uuid pk | |
| post_id | uuid fk posts | on delete cascade |
| user_id | uuid fk auth.users | on delete cascade |
| content | text not null | max 1000 |
| parent_id | uuid fk post_comments | nullable, reply-to |
| created_at | timestamptz default now() | index (post_id, created_at) |

RLS: SELECT/INSERT own if can view post; DELETE own or post owner.

### `post_saves` (bookmarks)
| column | type | notes |
|---|---|---|
| id | uuid pk | |
| post_id | uuid fk posts | on delete cascade |
| user_id | uuid fk auth.users | on delete cascade |
| created_at | timestamptz default now() | |
| unique (post_id, user_id) | | |

RLS: SELECT own only; INSERT/DELETE own.

### Storage
- Bucket `post-media` (private): objects `{user_id}/{uuid}.jpg|png|webp`.
  Client uploads via `uploadPostImage(bytes, name)`; feeds resolve display URLs
  via signed URLs (mirror `status-media`). Thumbnails: `CachedImage` decode-size
  caps (`maxWidthDiskCache` ~720) so feed rows render small variants.

### Service — `lib/services/posts.dart`
`PostsApi` facade (static, mirrors `Supa` style but isolated):
- `createPost({caption, imageDescription, media, visibility})`
- `fetchFeed({limit, before (cursor), forUserId?}) -> (List<Post>, hasMore)`
- `fetchProfilePosts(userId, {limit, before})`
- `feedAfter(postId)` / `feedBefore(postId)` for delta refresh
- `deletePost(postId)` (+ storage cleanup)
- `uploadPostImage(bytes, name) -> mediaPath`
- `postMediaUrl(path) -> signed URL`
- `toggleReaction(postId, emoji) -> {now: String?, reacted: bool}` (one per user)
- `removeReaction(postId)`
- `watchPost(postId) -> Stream<Post>` (for optimistic reconcile)
- `fetchPost(postId)`
- comments: `fetchComments(postId, {limit, before})`, `addComment(...)`,
  `deleteComment(...)`, realtime `watchComments(postId)`
- saves: `isSaved(postId)`, `toggleSave(postId)`, `fetchSavedPostIds(userId)`,
  `fetchSavedPosts({limit, before})`

### Model — `lib/models/post.dart`
`BroPost`: id, userId, caption, imageDescription, `List<PostMedia>` (`PostMedia{
path,width,height}`), visibility, createdAt, updatedAt; embedded
`PostAuthor` (id, username, displayName, avatarUrl) + `post_author` jsonb
denormalised by the DB view/function so the feed does not N+1 profiles.
Aggregates (counts computed in feed query/function): reactionCount,
myReaction, commentCount, viewerLikes? (no — engagement summary = reactions
breakdown + comments). `PostReactionSummary` derived from reaction rows.

## Component contracts
- `lib/posts/widgets/post_card.dart` — full post card (header, media carousel,
  caption, engagement, timestamp, more-menu). Used by mobile feed, desktop
  list, and (compact) by profile grid detail.
- `lib/posts/widgets/post_media_carousel.dart` — swipeable page view with dots,
  double-tap Love gesture, `PageController`, lazy `CachedImage`, fixed height
  via intrinsic aspect ratio placeholders to avoid layout jumps.
- `lib/posts/widgets/post_header.dart` — avatar + name + follow + timestamp +
  more-options popup.
- `lib/posts/widgets/post_caption.dart` — expandable caption + hashtag styling.
- `lib/posts/widgets/expanding_text.dart` — reusable click-to-expand text.
- `lib/posts/widgets/engagement_bar.dart` — reaction button + comments + share +
  save + engagement summary strip.
- `lib/posts/widgets/reactions/emoji_reactions.dart` — the signature animated
  reaction UI (see below).
- `lib/posts/widgets/reactions/reaction_tray.dart` — long-press tray.
- `lib/posts/widgets/reactions/reaction_selector.dart` — animated selector.
- `lib/posts/widgets/reactions/reaction_burst.dart` — floating emoji burst
  overlay (over the media).
- `lib/posts/widgets/reactions/reaction_summary_sheet.dart` — bottom sheet with
  grouped reactions + avatars.
- `lib/posts/screens/posts_feed_screen.dart` — mobile horizontal feed
  (compact+tablet) with infinite pagination.
- `lib/posts/screens/desktop_posts_screen.dart` — desktop multi-column layout:
  center feed + right discovery sidebar (suggested accounts via
  `getFriendSuggestions`, trending posts).
- `lib/posts/screens/post_composer_screen.dart` — create-post (mobile flow)
  with multi-image pick/reorder/preview/caption/visibility/publish progress.
- `lib/posts/screens/post_detail_screen.dart` — post detail + comments panel /
  desktop two-column detail; reusable comments sheet.
- `lib/posts/screens/comments_sheet.dart` — polished bottom sheet comments.
- `lib/posts/screens/profile_post_grid.dart` — profile post grid (used by
  profile screen integration point).
- `lib/routes/posts_routes.dart` — `buildPostsRoutes()` seam: `/posts`,
  `/posts/new`, `/posts/:postId`.
- `lib/posts/posts_theme.dart` — posts-specific typography/spacing tokens
  derived from brand values.

### Animated reaction system (`emoji_reactions.dart` + siblings)
Reactions: ❤️ Love, 😂 Haha, 🔥 Fire, 😮 Wow, 😢 Sad, 👏 Clap.
Identifier set `kPostReactionEmojis` shared with the DB CHECK.

Interaction model:
- Tap reaction button → opens animated selector (row of emoji, pop-in).
- Long-press the image/post → tray (larger emoji, long-press-drag select).
- Double-tap media → instant Love (heart burst + count update).
- Selected reaction shows animated "pressed-in" pill with the emoji.
- Tap the active pill again → removes reaction (with exit animation).
- Optimistic updates: local UI flips immediately; API result reconciles;
  rollback on failure; disabled/inert when `ConnectionMonitor.isOnline == false`
  with a calm toast (offline interaction state).
- One reaction per user per post (DB unique constraint authoritative).

Animation specs (native `AnimationController`s, `reduceMotionOf` disables): see
`docs/reaction_animations.md`. All controllers owned by small stateful widgets
that dispose them; off-screen posts pause their animation controllers
(`TickerMode`/listenable from scroll visibility).

## Interaction / gesture contract
- Feed scroll is the parent gesture; reaction gestures use
  `GestureDetector` with `LongPressGestureRecognizer` + `DoubleTapGestureRecognizer`
  competing via `RawGestureDetector` so they do not block vertical drag.
- Carousel horizontal drag is isolated from vertical feed scroll (PageView in
  horizontal axis is fine inside a vertical ListView).
- Desktop: hover shows subtle preview on emoji; click to select; keyboard focus
  (FocusableActionDetector + arrow keys like the existing `PressScale`).

## Navigation integration
- Add Posts as a primary destination. Mobile: add a 5th `NavigationDestination`
  to `HomeNavBar` (Posts, before Updates). Desktop: add a Posts `NavItem` in
  `NavSidebar`. Both read `AppNav` — extend `AppNav` (posts index + route).
  These are the *only* pre-existing files we may touch, and only to add the
  destination (reported during integration).
- Router: `PostsRoutePaths` in `lib/routes/posts_routes.dart`; hook
  `buildPostsRoutes()` into `_router` via a new `lib/routes/app_routes.dart`
  seam (main.dart untouched — main already spreads `buildSettingsRoutes()` and
  `buildNotificationRoutes()`, and we will NOT modify main.dart; route wiring
  is delivered as a blocker for the integrator, or via the existing spread
  pattern only if main.dart is approved as touched).

## Responsive behavior
- Compact (<600): single-column feed, bottom nav, FAB composer.
- Tablet (600–959): rail nav, feed centered (~640 max).
- Desktop (>=960): sidebar nav, 3-column (nav / feed ~680 / discovery ~320),
  discovery hidden below 1024. Post detail two-column.
- Composer: mobile full-screen flow; desktop constrained modal card.
- Breakpoints reuse `app_colors.screenSizeClassForWidth`.

## Performance
- `CachedImage` mem-cache capped to rendered size × dpr; feed uses
  `maxWidthDiskCache` 720.
- One `AnimationController` per visible reaction effect; dispose always.
- `VisibilityDetector`-style pause for off-screen emoji loops via
  `TickerMode` + `Scrollable.ensureVisible` check (or `SliverVisibility`).
- Pagination: `ListView.builder` with a bottom loader item; no full feed
  rebuild on reaction — only the reacted post's card updates
  (`RepaintBoundary` + guarded `setState` in the card).
- No Lottie/Rive runtime dependency; native controllers only (lightweight).

## Accessibility
- Semantics labels on every icon action; button/selected states on reactions.
- Keyboard: desktop reactions via `FocusableActionDetector` (Enter selects,
  arrows move), Esc closes selector/tray/sheet.
- Contrast: volt on dark (14.9:1), muted meets 4.5:1 on surface.
- Touch targets >=44 logical px for compact actions.
- `reduceMotion`: disables emoji loops and entrance springs.
- alt-text: composer collects `image_description`, shown in semantics.

## Tests
Owned test files under `test/posts/`:
- `reaction_state_test.dart` — optimistic add/change/remove/rollback state
  transitions, one-reaction invariant, offline handling.
- `reaction_animation_test.dart` — each emoji's controller fires within
  bounds; reduce-motion path skips loops; controllers disposed.
- `media_carousel_test.dart` — swipe next/prev, dot index, double-tap Love.
- `caption_expansion_test.dart` — expand/collapse.
- `composer_test.dart` — add/remove/reorder media, validation, publish guard,
  duplicate-publish prevention.
- `posts_api_test.dart` — service mapping (fake client) for feed cursor,
  reactions, comments, saves.
- `feed_pagination_test.dart` — builder cursor + hasMore + no duplicate keys.
- `responsive_layout_test.dart` — feed adapts at breakpoints, discovery sidebar
  hidden on narrow.
- `routes_test.dart` — `/posts`, `/posts/new`, `/posts/:id` resolve.
- `migration_test.dart`? No DB in CI — migration validated by review +
  `supabase` lint if available (documented as deploy gate).

## Status (this worktree, feature branch `feat/bro-posts`)
Done and verified:
- Migration, model, `PostsApi`, route seam, all screens (feed, desktop,
  composer, detail, comments sheet), reaction system (button/selector/tray/
  burst/summary), media carousel, post card, theme, nav seam.
- 13 tests under `test/posts/` green; `flutter analyze` clean; web build OK
  (`build/web`).
Fixed during testing (real bugs):
- `ReactionButton` double-decremented the count on removal (reconcile clamped).
- `ReactionBurst` in `ReactionButton` was unbounded (Stack assertion) — now
  sized.
- `CommentsSheet` composer did not restore text on failure, and its success
  path used `setState(() => _future = _withComment(...))` (returned a Future).
  Both fixed.
Remaining integration/follow-ups (for the integrator, not blocking compile):
- Profile post grid (`profile_post_grid.dart`) + wiring into the profile
  screen — profile files live in the shared tree and are owned by another
  agent; leave to integration.
- Migration deploy gate (Supabase) must run before any post feature works in
  production (AGENTS.md #5).
- `get_posts_feed`/`get_trending_posts` do not return `is_following`; the
  post header follows optimistically. Add `is_following` to the RPCs for
  server-authoritative follow state.

## Deliverables order (waves)
1. Migration + models + service + route seam (foundation).
2. Reaction system (signature feature) + tests.
3. Feed card + carousel + feed screen (mobile) + pagination tests.
4. Comments sheet + detail screen + tests.
5. Composer + profile grid + tests.
6. Desktop adaptation (sidebar discovery, desktop feed) + responsive tests.
7. Docs (`reaction_animations.md`, this plan) + full verification gate.

## Known risks / notes
- Backend migration needs a production deploy gate (Supabase) — client lands
  first; issue must stay open until migration is deployed (per AGENTS.md #5).
- `HomeNavBar`/`NavSidebar`/`AppNav` additions are the only pre-existing-file
  edits; everything else is new files in `lib/posts/`, `lib/models/`,
  `lib/services/`, `lib/routes/`, `supabase/migrations/`, `test/posts/`.
- Emoji variance: use explicit Unicode codepoints (VS16) so rendering is
  consistent across Android/web.
