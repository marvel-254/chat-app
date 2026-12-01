# Bro Discover page improvements

Status: plan only. No feature code changed.

## Requirements

### Overview and goals
Make Discover a real, reachable surface: a vertical short-video feed built from the user's interests, with working search, saves, pagination, and feedback signals — while keeping the YouTube key server-side and staying inside quota.

### Scope
- **In scope:** the Discover screen (`lib/screens/bro_discover_screen.dart`), its route and navigation entry, the discover repository/service contract, saved videos, interests, interaction events, and the `youtube-search` contract it depends on.
- **Out of scope:** Bro Music, sharing videos into chats, an official "Shorts" replica, recommendations ML, and hosting/proxying/caching provider media.

### Functional requirements
- Discover is reachable from the app shell on compact, tablet and desktop widths.
- The feed loads on open, scrolls/pages indefinitely while a page token exists, never repeats a video, and replaces stale results when the topic changes.
- One active category at a time, plus a "For you" mix from saved interests; interests persist across sessions.
- Search returns results for the submitted query and survives a rebuild without re-querying.
- Each video can be saved/unsaved, copied as a link, and marked "not interested"; saved videos are listed and removable.
- Impression/play/save/skip events are recorded only for real user actions, never for prefetched cards.

### Non-functional requirements
- No provider key in the client. The client never calls `googleapis.com` directly.
- Every request is attributable to a signed-in user and bounded (query length, `maxResults`, timeout, cancellation).
- Feed must not thrash quota: no request per widget build, debounce search, one in-flight feed request per generation.
- UI uses `app_colors.P.*`, `app_text.*`, `ResponsiveAppShell` and existing motion primitives.

## Current state (evidence)

**The page is not shipped.** `BroDiscoverScreen` has no GoRoute in `lib/main.dart`, no destination in `NavSidebar` or `HomeNavBar`, and no reference anywhere except the assessment doc. `flutter analyze` reports **51 issues** for the screen and its services, including `undefined_class YouTubeVideo`, `undefined_identifier Supa`, `creation_with_non_type _LoadingState/_EmptyState/_VideoFeed`, `undefined_method Shimmer`, and `OutlinedButton.onPressed`.

**The screen and the backend disagree.** The screen drives `YouTubeService.search()` (a facade over `DiscoverRepository` + the `youtube-search` Edge Function), but then reads `_youtubeService as dynamic?._nextPageToken` — invalid Dart — while `pageToken` is accepted by `_loadVideos` and never forwarded to `search()`. `_hasMore`, `_currentPage` and `_isRefreshing` are dead state.

**Search burns quota.** `_buildSearchResults` constructs `future: _youtubeService.search(...)` inside the builder, so every rebuild (each keystroke sets `_isSearching`) fires a new function call. `_onSearchSubmitted` discards the query and reloads `entertainment`. `_searchHistory` is cleared on every load and never persisted, although `shared_preferences` is already a dependency.

**Layout is broken by construction.** `_buildTrending` passes the `Future<void>` from `_loadVideos` into `Expanded`; interest chips sit inside `AppBar.actions` (no scroll, no overflow handling) and are duplicated in a separate Interests tab; the in-page 5-item `BottomNavigationBar` duplicates the app shell; `_buildEmptyState`/`_buildErrorState` calls do not match their signatures; skeleton uses a `Shimmer` class that is not a dependency.

**Saved state is fake.** `_saveVideo` is never referenced. There is no unsave, no duplicate guard, and the repository query `getDiscoveredVideos` returns raw rows with no model. The save requirement is also unsafe: `saveDiscoveredVideo` declares `thumbnailUrl`/`canonicalUrl` as `String?` but inserts them into `text not null` columns, and the linked database has **no unique index** on `(user_id, provider, external_video_id)`, so re-saving duplicates rows.

**Interests are read but never written.** `Supa.getUserInterests` is called on init; `Supa.setUserInterests` exists and is unused, so chips reset on every launch and never influence the feed.

**The deployed function is ahead of the repo.** Verified against the linked project (`youtube-search` v4, active):
- `POST {searchType:"search", query, maxResults, pageToken}` → `{videos, nextPageToken, totalResults, cached}`; each video has `videoId, title, creatorName, description, thumbnailUrl, publishedAt, duration, viewCount, likeCount, embeddable, available, provider`.
- `POST {searchType:"videos", videoId}` returns the same shape and the repository's `details()` path relies on it; the local `supabase/functions/youtube-search/index.ts` has **no `videos` branch and no cache**, so the checked-in source cannot reproduce v4.
- The database has `discover_provider_cache` (`cache_key, provider, payload, fetched_at, expires_at`), which exists in **no local migration**; the deployed function already returns `cached`. There is also a deployed `catalog-search` function with no local source.
- The function accepts the public anon key with **no user check** — an unauthenticated curl with the anon key returned live YouTube data. Anyone holding the anon key can spend the project's YouTube quota.

**No playback path exists.** `pubspec.yaml` has no webview, YouTube player, or `video_player` package; `url_launcher` is present. `_onVideoSelected` shows a SnackBar, and the assessment already flags that no approved embedded player exists.

**Adjacent failures in the same facade.** `Supa.addFavoriteTrack` writes `title`/`artist_name` into `music_favorites`, which has only `user_id, track_id, created_at`; `getFavoriteTracks`/`getPlaylistTracks` join `music_tracks.stream_url`, which does not exist. These are music-scope but prove the facade was never executed against the live schema.

## Technical design

### Key decisions
1. **Rebuild the screen around `DiscoverRepository`/`DiscoverPage`, not `YouTubeService`.** The facade loses the next-page token and the `cached` flag; the screen should consume typed results and keep `YouTubeService` only for compatibility callers. `DiscoverPage` gains `totalResults`, `cached`, and the raw `provider` used for event logging.
2. **One controller, no work in `build`.** Introduce `_DiscoverController` (or a `ChangeNotifier`) owning `videos`, `query`, `pageToken`, `generation`, `isLoading`, `error`, `savedIds`. Every user action creates a new generation; late responses are dropped. Search results become an explicit state, not a `FutureBuilder`.
3. **Add a personalization MVP before any scoring model.** Feed source = selected interests (persisted) or a default set. Merge per-topic pages round-robin, dedupe by `videoId`, and filter anything the user marked `not interested`. Save/share/skip events are the raw material for later weighting.
4. **Playback stays in the app via the official IFrame Player API.** Use an embedded YouTube player (no media download, no proxy, no scraping, no API key for playback). Package choice is constrained by the pinned toolchain (Flutter 3.47.7 / Dart 3.13.7 in CI): `youtube_player` 4.x is the maintained successor but requires Flutter 3.50+/Dart 3.14+, while `youtube_player_iframe` 6.x (Android, iOS, macOS, web; wraps `webview_flutter`) resolves on the current toolchain but is marked unmaintained/superseded. Recommended: `youtube_player_iframe ^6.0.2` now behind a thin `DiscoverPlayerController`, migrate to `youtube_player` when the Flutter pin moves. Verified with `flutter pub add --dry-run` on this toolchain: it resolves to 6.0.2 and adds six packages (`youtube_player_iframe`, `youtube_player_iframe_web`, `webview_flutter` and its android/wkwebview/platform-interface packages); `pubspec.yaml` was left unchanged. Keep the external `url_launcher` handoff as the fallback when the player cannot load (error 101/150/153, missing plugin, unsupported platform).
    Autoplay policy: browsers block unmuted autoplay, so the feed autoplays muted and offers a tap-to-unmute control. YouTube's Required Minimum Functionality requires playback only when the player is visible and more than half on screen, at most one autoplaying player at a time, and clickable thumbnails at least 120×70. Keep YouTube's own controls and branding visible — do not overlay or hide them, and do not build a Shorts clone.
5. **Navigation gets a single source of truth.** Discover becomes a shell destination. Adding a sixth item is tight on 360 dp phones, so extract `lib/navigation/app_destinations.dart` (route, label, icons, index) used by `HomeNavBar`, `NavSidebar`, `ResponsiveAppShell` and every `navIndex:` call site. Proposed order: Chats 0, Discover 1, Circles 2, Status 3, Calls 4, Settings 5. Fallback if 6 labels are unusable at 360 dp: keep 5 destinations and put Discover behind the Chats header and sidebar, with the route still `/discover` — but pick one before editing call sites.

### Proposed screen shape
- `ResponsiveAppShell(title: 'Discover', navIndex: <discover>, subtitle: ...)`; remove the in-page bottom bar and the `AppBar` chips.
- Top: a "For you" row of topic chips (horizontally scrollable, single-select) plus a search icon that pushes a dedicated search route or opens a sheet.
- Body: `PageView.builder(scrollDirection: Axis.vertical)` over the video deck, one card per page with thumbnail, title, creator, duration badge, Save/Copy link/More actions, and a "Skip" affordance. Prefetch at `index >= videos.length - 3`; stop when `nextPageToken == null`.
- Player lifecycle: create the player lazily for the current page only, pause/dispose when the page is no longer >50% visible or the route is covered, pause on call start/background, and keep exactly one player instance. `DiscoverVideo.isPlayableCandidate` already excludes non-embeddable videos, so the feed only contains embeddable candidates.
- Saved: a `Saved` tab/sheet listing `discover_saved_videos` with thumbnails and remove action.
- States: loading skeleton (custom `AnimatedContainer` shimmer, no new package), empty-with-interests prompt, error with retry, offline banner via `connectivity_plus` (already a dependency).

### Backend work
- **Reconcile the function source.** Bring the deployed v4 behavior into `supabase/functions/youtube-search/index.ts`: `videos` branch, `discover_provider_cache` read/write with TTL, `cached` in the response, and the same field names the client parses. Add a migration that creates `discover_provider_cache` locally (RLS: no client access; service-role only) so the schema is reproducible. Investigate `catalog-search` before the next deploy — the repo cannot currently redeploy the project's function set without deleting it.
- **Authorize and limit.** Verify the caller's JWT with `auth.getUser` (reject anon), then apply a per-user short-window quota using the existing atomic-claim pattern from `20261120120000_call_sessions.sql` (`claim_bro_turn`). Validate `maxResults ≤ 12`, `query` length, and token shape. Return 401/429 with safe messages; never log keys or raw provider paths.
- **Saved-video integrity.** Migration: dedupe existing rows, then add `unique (user_id, provider, external_video_id)`; add `not interested` support (either filter from `discover_events` or a small `discover_hidden_videos` table with RLS).
- **Retention.** Add a cleanup policy for `discover_provider_cache` (expired rows) and cap `discover_events` growth per user.

### File map
- Rewrite: `lib/screens/bro_discover_screen.dart` (or split into `discover_screen.dart` + `discover_card.dart` + `discover_controller.dart`).
- Add: `lib/screens/discover_video_detail_screen.dart`, `lib/services/providers/discover_controller.dart`, `lib/navigation/app_destinations.dart`.
- Modify: `lib/main.dart` (route), `lib/widgets/home_nav_bar.dart`, `lib/screens/navigation/nav_sidebar.dart`, `lib/models/discover_video.dart` (`cached`/`totalResults`), `lib/services/providers/discover_repository.dart` (typed errors, timeout), `lib/services/supabase.dart` (save/unsave/interest/event helpers), `supabase/functions/youtube-search/index.ts`, new migration, `test/` additions.

## Testing

### Validation approach
Unit-test the repository and controller with a fake `EdgeInvoker` (no network, no YouTube quota); widget-test states with a fake controller; verify RLS and function authorization against the linked project with SQL and one authenticated/one anonymous HTTP call.

### Key scenarios
- Repository parses the deployed `videos` shape, drops non-playable items, and exposes `nextPageToken`/`cached`.
- Pagination appends unique videos, stops on `null` token, and a stale generation's late response is ignored.
- Search fires once per submitted query and zero times per rebuild; history persists via `shared_preferences`.
- Save then unsave toggles the card, survives reopening Saved, and produces exactly one row (unique constraint).
- Interest selection persists across restarts and changes the feed source.
- An anonymous `youtube-search` call is rejected; an authenticated call beyond the rate limit returns 429.
- Analyzer reports zero issues for every touched file; the whole-project analyzer baseline does not get worse.

## Delivery steps

### ✓ Step 0: Assessment and backend verification
Existing work catalogued; deployed function and schema inspected; quota and authorization gaps confirmed. No code shipped.

### * Step 1: Make Discover buildable and reachable
The page compiles, has a route, and appears in the shell on all three widths.
- Fix imports (`services/youtube_service/youtube_service.dart`, `services/supabase.dart`), remove `Shimmer`/future-in-build usage, and delete the duplicated bottom nav and AppBar chips.
- Introduce `app_destinations.dart`; add `/discover` to the router and Discover to `HomeNavBar`/`NavSidebar`; update `navIndex:` call sites consistently.
- Replace the current body with the vertical deck and the four explicit states; analyzer clean for the touched files.

### Step 2: Correct feed, pagination and search
One in-flight request per generation; pages append; search is debounced and isolated from the feed.
- Add the controller with generation tokens, dedupe, and prefetch threshold.
- Forward `pageToken`, use `nextPageToken`, and stop at the end; log errors without leaking payloads.
- Move search to a real query state; persist history; add empty/error handling.

### Step 3: Interests, saves and signals
User choices persist, duplicate saves are impossible, and interactions are recorded once.
- Wire `setUserInterests` and derive the feed mix from interests; add a "not interested" filter.
- Make save/unsave optimistic with rollback; add the Saved list.
- Emit impression/play/save/skip events with the minimum fields; no events for prefetched cards.
- Migration: unique save index, cache table, retention cleanup; dedupe existing rows first.

### Step 4: In-app playback
Videos play inside the app without breaking layout, quota or YouTube policy.
- Add the player dependency behind a small adapter so it can be swapped; play by `videoId` from the deployed function response.
- Muted autoplay only while the player is more than half visible; tap-to-unmute; exactly one player; pause and dispose off-screen and on call/background.
- Keep YouTube's controls and branding unmodified; app chrome stays outside the player rectangle.
- Fallback on load error (101/150/153) or unsupported platform: thumbnail plus "Open on YouTube" via `url_launcher`; "Copy link" uses `Clipboard` (no `share_plus` dependency).
- Verify on Flutter Web and Android: first play, swipe between videos, backgrounding, incoming call, fullscreen, blocked-embed errors.

### Step 5: Harden and reconcile the backend
The repo can reproduce the deployed function, and only signed-in, rate-limited users can call it.
- Port the deployed `videos`/cache behavior into the checked-in function; add JWT verification and the per-user quota RPC; validate inputs.
- Resolve the `catalog-search` version mismatch before any deploy; add Deno tests for its lifetime and timeout behavior.
- Add Deno tests for auth, quota, cache hit/expiry, and provider error mapping.

### Step 6: Verification and release
- `flutter analyze` clean on all touched files; focused unit/widget tests green; test suite unchanged elsewhere.
- Manual pass on web (compact + desktop) and Android: cold open, topic switch, infinite scroll, search, save/unsave, detail, network failure, anonymous rejection.
- No deploy or push without explicit approval.

## Risks

| Risk | Severity | Mitigation |
| --- | --- | --- |
| Page is dead code, so "improvements" can silently ship nothing | High | Step 1 requires the route + navigation test before UI work |
| Nav index remap breaks unrelated screens | High | Single destination constant + analyzer/test gate on all `navIndex` call sites |
| Deployed function cannot be reproduced from the repo | High | Reconcile source and add the cache migration before the next deploy |
| Anonymous callers can exhaust YouTube quota | High | JWT verification + per-user quota in Step 5 |
| Duplicate saved rows / null inserts | High | Unique index + dedupe + non-null model fields |
| Search rebuild storm | Medium | Controller-owned state; debounce; test the call count |
| Player package is a new build surface on Android + web | High | Thin adapter, fallback handoff, verify both targets before wiring autoplay |
| `youtube_player_iframe` is superseded by `youtube_player`, which needs Flutter 3.50+ | Medium | Pin 6.x now; migrate when the CI Flutter pin moves (three workflow files) |
| Mobile WebView autoplay/perf and desktop iframe limitations | Medium | Muted autoplay, one live player, lazy creation, dispose off-screen; test on low-end Android |
| YouTube Terms (branding, controls, visible-only autoplay, no media hosting) | High | Keep native controls/branding, respect the >50% visibility and one-player rules, never proxy or download streams |
