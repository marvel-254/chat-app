# BRO Posts — Competitive Audit, Product Upgrade & Implementation

Branch: `feat/bro-posts-upgrade` (isolated worktree `.worktrees/posts-upgrade`).
Base: local `main` (7a3f0b1) + `origin/main` (bd06926, PR #348 Posts MVP).
Backend: Supabase (Postgres + Storage + RLS + RPCs). No replacement backend.

---

## 1. Baseline audit (before this work)

The shipped MVP (`20270103000000_bro_posts.sql`, `lib/posts/*`, `lib/services/posts.dart`) provided:

- Private `post-media` bucket with owner-bound upload/delete and post-audience-bound signed read URLs; TTL-aware per-user URL cache.
- `posts`, `post_reactions`, `post_comments`, `post_saves` with RLS and `posts_visible_to` audience helper (`everyone`, `followers`, `close_friends`, `only_me`).
- RPCs: `get_posts_feed`, `get_post`, `get_saved_posts`, `get_trending_posts`, `set_post_reaction`, `delete_post_reaction`.
- Cursor feed (`created_at` descending), memoised signed URLs, per-card optimistic reactions with rollback, animated reaction system (selector, long-press tray, double-tap Love, burst, summary sheet), multi-image composer with reorder/validation/progress, desktop discovery rail, nav dock entries.

### Confirmed defects and gaps (traced UI → service → Supabase)

| # | Severity | Finding |
|---|---|---|
| 1 | P0 | `PostCard` `onMore: () {}` placeholder in feed; no post actions menu. Bookmark icon in `_Engagement` called `onMore`, so save/share/report/hide/edit/delete were all dead. |
| 2 | P0 | `PostCard._goProfile` empty; author avatar/name taps did nothing (dead profile navigation). |
| 3 | P0 | Desktop `_RailButton.onTap: () {}` and discovery `Follow` button `onPressed: () {}` were dead controls. |
| 4 | P0 | `PostDetailScreen` desktop comments panel was `_CommentsPanelPlaceholder` ("Comments open in a sheet. (Hook wired by desktop screen.)") — never wired. |
| 5 | P0 | `UserProfileScreen` had zero Posts integration (no profile grid, post count or saved area). `get_posts_feed(p_for_user)` and `get_saved_posts` were unreachable from UI. |
| 6 | P0 | No post edit/delete; no comment edit/delete/reactions; no comment pagination (fixed 50-row fetch, `before` unused in UI); `parent_id` stored but never rendered as a thread. |
| 7 | P0 | No sharing at all; no copy link, no share to Bro chats, no native share, no share-link parsing or deep-link handling for web/Android. Router had `/posts/:id` only for in-app pushes. |
| 8 | P0 | No post reporting, hiding, or blocking from Posts despite `blocked_users` and `user_reports` existing. `posts_visible_to` ignored blocks. |
| 9 | P0 | No DB rate limiting on spam-sensitive inserts (posts/comments/reactions); `set_post_reaction` had unpinned `search_path`. Global realtime publication for `post_reactions` had no targeted client subscribers. |
| 10 | P1 | Feed had no pull-to-refresh, no auto infinite-scroll trigger (only "Load more" button), no reconnect refresh, no skeleton/empty-tab states, no feed modes. |
| 11 | P1 | `PostHeader._following` always initialised false → "Follow" shown to users already following; plan doc flagged missing `is_following`. |
| 12 | P1 | `CommentsSheet.onCommentCountChanged` sent `initialCount + 1` on every submit → stale count after multiple comments in one session. |
| 13 | P1 | Composer had no draft save/restore, no crop/aspect-ratio, no alt-text field, no upload cancellation; retry re-uploaded already-uploaded images. |
| 14 | P1 | `get_posts_feed` and `get_trending_posts` used `left join post_reactions` × `left join post_comments` (O(R×C) row multiplication, `count(distinct)` mitigation). |
| 15 | P2 | Reaction breakdown (`reaction_summary_sheet.dart`) existed but was not reachable; no notifications for replies/reactions on a user's post. |
| 16 | P3 | Video publishing, Upstash Redis caching/rate-limiting, Edge Function background media processing — not justified by current measured bottlenecks. |

### Competitive comparison

| Capability | Instagram | Facebook | Telegram | TikTok | Bro baseline | Bro after upgrade |
|---|---|---|---|---|---|---|
| Visual-first feed | Yes | Mixed | Channels | Full-screen | Single-column | Tabs (All/Following/For you/Saved), responsive grid, skeletons, pull-to-refresh |
| Media presentation | Carousel | Carousel | Lightweight | Immersive | Carousel + full-res | 720px transformed thumbnails, full-res detail, carousel |
| Reactions | Heart + double-tap | Emoji set | Emoji | Heart | 6 animated emojis | + comment reactions, breakdown strip, summary sheet |
| Threaded comments | Limited | Deep threads | Replies | Flat | Flat, count-only | One-level threads, reply context, edit/delete, reactions, cursor pagination |
| Sharing | DM | Share/Messenger | Forward | Share | None | Bro chats, copy stable URL, native share, tappable links in chat |
| Publishing | Multi-image | Multi-image | Media | Video-first | Multi-image | + crop/aspect ratios, alt text, encrypted drafts, cancel/resume upload |
| Discovery | Explore/Reels | Friends | Channels | For You | Trending rail (desktop) | + For you ranking foundation, Follow suggestions with real follow |
| Moderation | Hide/report/block | Report/block | Block | Report | None | Hide-for-me, report post, block user, DB block-aware visibility |
| Privacy | Close friends | Audience | Private chats | Private | Audience choices | + block-aware RLS, private post URLs, hide-aware storage policy |

**Essential for Bro:** rich reactions, threaded comments, creator profiles, multi-image publishing, audience controls, sharing into chats, moderation, fast light UI.
**Deliberately not copied:** video-first full-screen autoplay, deep comment nesting, algorithmic opaque ranking, Redis-as-source-of-truth, heavy Lottie/Rive runtimes.

---

## 2. Architecture & implementation

### Backend (`supabase/migrations/20270104000000_posts_upgrade.sql`, additive)

- Replaced `posts_visible_to` with block-aware predicate and pinned `search_path = ''`.
- Added `post_hides` (viewer-private hide-for-me) and tightened "Viewers read post media" storage policy to respect hides.
- Added `updated_at` to `post_comments`, identity guard trigger, author UPDATE policy.
- Added `post_comment_reactions` + `set_post_comment_reaction` RPC (SECURITY DEFINER, pinned search_path, validated audience).
- Rewrote `set_post_reaction` / `delete_post_reaction` with pinned `search_path`, rate limit, hide awareness.
- Added DB-level sliding-window insert rate limits (posts 6/min & 30/hr, comments 15/min & 100/hr, reactions 60/min).
- Replaced O(R×C) multiplications in `get_posts_feed`, `get_trending_posts`, `get_saved_posts`, `get_post` with scalar subqueries; added `is_following`, `is_hidden`, `reaction_breakdown` JSONB; added 5-arg `get_posts_feed(..., p_mode)` overload (`all`, `following`, `for_you`) while keeping the 4-arg signature backwards-compatible.
- Added keyset-cursor `get_post_comments` RPC with author + reply context + reactions.
- Added notification triggers writing `post_comment` / `post_reaction` events into the existing `bro_notification_events` table (no content stored, skips self and blocked users).
- Removed `post_reactions` from global realtime publication; kept targeted `post_comments` only.

### Client

- `lib/services/posts.dart`: share/deep-link builders + parser, thumbnail transforms with fallback, `updatePost`, `fetchCommentsPage`, `editComment`, `setCommentReaction`, `hidePost`/`unhidePost`, `reportPost`, `fetchFeed(mode:)`, upload cancellation via `StorageRetryController`.
- `lib/models/post.dart`: `isFollowing`, `isHidden`, `reactionBreakdown`, `PostComment` reply context/reactions/edited, `PostCommentsPage`.
- `lib/services/posts_draft.dart`: encrypted per-account draft persistence (OfflineBlobStore + SharedPreferences), pure manifest codec.
- `lib/posts/screens/*`: feed tabs + pull-to-refresh + auto pagination; comments sheet/panel with threads, edit/delete, reactions, pagination; composer with crop/aspect ratio, alt text, drafts, cancel/resume upload, edit mode; post detail with real desktop comments side panel; desktop rail + real follow/trending/profile actions; share sheet; profile posts grid.
- `lib/posts/widgets/*`: action menu (save/share/copy/native share/reactions/hide/report/block/edit/delete), tappable post links in chat, post card with always-visible comment action, share & bookmark, server-authoritative follow pill.
- `lib/routes/posts_routes.dart`: `/posts`, `/posts/new`, `/posts/saved`, `/posts/:postId/edit`, `/posts/:postId`, `/post/:postId` alias.
- Integration: `lib/main.dart` `/app/...` web deep-link normalisation; Android manifest App Links + custom scheme; `chat_screen.dart` tappable shared post links; `notification_center_screen.dart` routes post social events to the post.
