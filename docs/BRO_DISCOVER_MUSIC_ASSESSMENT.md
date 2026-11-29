# Bro Discover + Bro Music: Phase 0 Assessment

Status: assessment plus implementation progress. The original Phase 0 findings below are retained verbatim as the baseline.

## Progress after Phase 0 (branch `fix/discover-music-nav`)

- The inherited compile failures were repaired in `fix/discover-music-repair`: provider-neutral models, `DiscoverRepository` / `MusicRepository` behind an injectable Edge Function boundary, rewritten screens, and placeholder-only `.env.example` with no client provider key. Verified with `flutter analyze --no-fatal-infos` (no issues).
- Added `/discover` and `/music` GoRouter routes, two `NavSidebar` destinations for tablet/desktop, and an Explore menu in the Chats app bar for compact screens. Chats remains the default route.
- Added `test/discover_music_repository_test.dart` covering request shapes and provider result filtering.

### Deployment blockers still open

- Migration `20261126000000_bro_discover_music.sql` is pending in the linked project (`supabase migration list --linked` shows an empty remote timestamp). It needs cross-user RLS/grant tests before push.
- `youtube-search` and `audius-search` are not deployed; only `call-turn` and `push-new-message` are active. `YOUTUBE_API_KEY` is not set among Supabase secrets.
- Originally `youtube-search` requested `contentDetails` / `status` from `search.list`, which only returns `snippet`. It now calls `videos.list` for duration, privacy and embeddable fields. It still needs `YOUTUBE_API_KEY` as a Supabase secret before provider calls succeed.
- Originally `audius-search` called `/v1/tracks/popular` (HTTP 400) and mapped fields that do not exist. It now uses `/v1/tracks/trending`, `/v1/tracks/search?query=...`, `/v1/tracks/<id>` and `/v1/users/<id>` with the live `data[]` shape.
- Migration now allows a null thumbnail (the client treats it as optional) and grants SELECT/INSERT/UPDATE/DELETE to authenticated and SELECT to anon so RLS policy subqueries can be evaluated. PGlite coverage lives in `supabase/tests/discover_music.mjs` and runs in `supabase.yml`.

## 1. Existing architecture (evidence)

- Flutter app, package `bro_chat`, repo `marvel-254/chat_app`, version `1.6.2+37`.
- Navigation is GoRouter in `lib/main.dart:221`. Current routes cover auth, onboarding, circles, conversations, status, settings, calls, chat, profile and friendship timeline. There is no `/discover` or `/music` route.
- Primary authenticated shell is `ResponsiveAppShell` (`lib/widgets/responsive_app_shell.dart`) with `NavSidebar` (`lib/screens/navigation/nav_sidebar.dart`). The sidebar currently has five destinations: Chats, Circles, Calls, Status, Settings (`nav_sidebar.dart:31-62`).
- State management is `setState`, `StreamBuilder`, and service singletons (`Supa`, `SignalE2ee`, `Calls`). No DI framework.
- Theme tokens live in `lib/theme/app_colors.dart` (`P.*`, `desktopBreakpoint`, `ScreenSizeClass`). New UI must use these tokens.
- Existing media dependencies: `audioplayers: ^6.8.1` is already used by voice notes (`lib/screens/chat/chat_screen.dart`) and call feedback (`lib/services/call_feedback.dart`). `flutter_webrtc` is used for calls. There is no WebView or YouTube player dependency.
- Messaging, E2EE, calls, Circles and push are working production paths. They must not be replaced.

## 2. Live Supabase review

- No `discover_*` or `music_*` tables exist in the linked production database. The only deployed Edge Functions are `call-turn` and `push-new-message`.
- Pending local migration `supabase/migrations/20261126000000_bro_discover_music.sql` (288 lines) defines all nine required logical tables:
  `discover_saved_videos`, `discover_interests`, `discover_events`, `music_tracks`, `music_favorites`, `music_playlists`, `music_playlist_tracks`, `music_history`, `music_events`.
- The migration enables RLS on all nine tables and adds indexes and ownership policies. It does not yet have cross-user security tests, public-playlist read policy verification, grants validation, or provider metadata refresh/retention rules.
- Uncommitted Edge Functions exist locally (`supabase/functions/youtube-search/`, `supabase/functions/audius-search/`) but are not deployed. `youtube-search/index.ts:124` reads `YOUTUBE_API_KEY` from Edge Function secrets, which is the correct server-side pattern.

## 3. Existing uncommitted work

The other agent left a substantial but unfinished implementation in the working tree:

| Area | Files | State |
| --- | --- | --- |
| UI | `lib/screens/bro_discover_screen.dart` (680 lines), `lib/screens/bro_music_screen.dart` (818 lines) | Present, not wired to navigation, no approved YouTube player |
| Services | `lib/services/youtube_service/` (442 lines), `lib/services/audius_service/` (323 lines) | Present, compile failures |
| Edge Functions | `supabase/functions/youtube-search/`, `supabase/functions/audius-search/` | Present, not deployed |
| Database | `supabase/migrations/20261126000000_bro_discover_music.sql` | Pending, no RLS tests |
| Supabase facade | `lib/services/supabase.dart` | 251 added lines appear after the class closing brace; `static` members at top level are invalid Dart |

Current `flutter analyze --no-fatal-infos` reports 1109 issues. Largest concentrations: `supabase.dart` (232), `chat_screen.dart` (117), `call_screen.dart` (101), `youtube_service.dart` (85), `bro_music_screen.dart` (75), `bro_discover_screen.dart` (51). Some are in files unrelated to this feature and need separate triage.

Critical findings:
- `bro_discover_screen.dart:58-61` reads `YOUTUBE_API_KEY` with `String.fromEnvironment`. That embeds the value in clients; a restricted Android key is still required if this path is kept, and server-side proxying via the Edge Function is preferred.
- `bro_discover_screen.dart:606` says a video player would be opened "in a full implementation". No embedded YouTube player exists.
- No `/discover` or `/music` routes and no sidebar destinations.
- No provider models shared between chat previews, screens and repositories.
- No pagination cancellation, quota/backoff observability, RLS tests, playback lifecycle tests, or chat integration.

## 4. Product and compliance constraints

- Do not host, cache, download, or extract YouTube media. Use an approved embedded player and preserve branding, controls and attribution.
- Treat YouTube Shorts as a candidate-discovery feed, not an official Shorts replica. Never label a video as an official Short unless verified.
- Respect Audius per-track API streaming availability and attribution. No downloads, no proxying or caching of provider media.
- YouTube key must stay server-side where practical; if a client key is used it must be restricted to the Android package and signing certificate.
- No credentials in source or tracked config. Use Supabase secrets and GitHub secrets.

## 5. Proposed integration architecture

1. **Domain models** in `lib/models/discover_video.dart` and `lib/models/music_track.dart`: provider-neutral, serializable, include canonical URL and attribution, plus `evert` availability fields.
2. **Provider repositories**: rework existing `youtube_service` and `audius_service` into repository classes with pagination tokens, timeouts, typed failures, cancellation, and no UI imports.
3. **Server boundary**: deploy `youtube-search` and `audius-search` Edge Functions. Client calls Supabase Functions with the authenticated JWT. Provider keys remain Supabase secrets. Add rate limiting and request logging without secrets.
4. **Supabase facade**: move appended discover/music methods inside the `Supa` class, or split into `lib/services/discover_store.dart` and `lib/services/music_store.dart` with thin `Supa` delegates.
5. **Navigation**: add `/discover` and `/music` routes in `lib/main.dart` and two sidebar destinations in `NavSidebar`, keeping Chats as the default. Desktop/tablet continue to use `ResponsiveAppShell`.
6. **UI**: reuse `ResponsiveAppShell`, `app_colors.P.*`, and existing loading/error widgets. Discover feed owns one active player at a time; Music owns one `audioplayers` instance with a mini-player and full player.
7. **Chat sharing**: add rich message subtypes or a preview envelope for video/track references. Store external IDs and metadata only. Playback starts only after explicit user action.
8. **Recommendations**: start with explainable scoring from interests, saves, completion, skips and freshness. Weights in config. No advanced AI.

## 6. Files expected to change

- New: `lib/models/discover_video.dart`, `lib/models/music_track.dart`, repositories, stores, player controllers, tests.
- Modified: `lib/main.dart`, `lib/screens/navigation/nav_sidebar.dart`, `lib/services/supabase.dart`, existing discover/music screens and services, `supabase/migrations/20261126000000_bro_discover_music.sql`, `scripts/build.sh`, `.env.example`, `docs/`.
- Added documentation: provider setup, API key restrictions, troubleshooting, known limitations.

## 7. Risk assessment

| Risk | Severity | Mitigation |
| --- | --- | --- |
| Uncommitted code has 1109 analyzer issues | High | Fix in isolated batches; keep working messaging paths untouched |
| Misplaced `Supa` methods invalidate `supabase.dart` | High | Move into class or split stores before any other work |
| YouTube key embedded client-side | High | Prefer Edge Function; restrict key if direct path remains |
| No approved embedded player | High | Add supported player dependency/implementation before feed work |
| Pending DB migration has no security tests | High | Add cross-user RLS tests and grants checks before push |
| Provider quota exhaustion | Medium | Server-side cache of metadata, pagination, debounce, backoff |
| Music playback conflicts with calls | Medium | Pause/stop on call start; audio focus and lifecycle tests |
| Navigation disruption | Medium | Add routes/destinations additively; keep Chats default |
| UI scope too large | Medium | Ship provider-backed MVP first; polish after acceptance |

## 8. Implementation sequence

1. Salvage the existing work: fix `supabase.dart` placement and compile errors in the two services/screens, in an isolated worktree, without touching unrelated broken files.
2. Phase 1: models, repositories, Edge Function deployment, configuration and API tests.
3. Phase 2: Music home, search, player, favourites, playlists, history.
4. Phase 3: Discover search, candidate filtering, vertical feed, approved embedded player.
5. Phase 4: push migration, RLS/grant tests, basic scoring.
6. Phase 5: share into chats with rich previews.
7. Phase 6: full gate, Android build, provider failure and lifecycle tests.

## 9. Recommended first move

Repair the inherited compile errors in the discover/music layer and establish the provider models/repositories. That is the only path that makes every later phase verifiable. Approve this move to begin.
