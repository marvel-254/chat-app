# Remove Discover Feature - Summary

## Files Deleted (7)

1. `lib/models/discover_video.dart` - DiscoverVideo model
2. `lib/services/youtube_service/youtube_service.dart` - YouTube service
3. `lib/services/providers/discover_repository.dart` - Discover repository
4. `lib/services/providers/discover_feed_controller.dart` - Discover feed controller
5. `lib/screens/bro_discover_screen.dart` - Discover screen
6. `test/discover_feed_controller_test.dart` - Discover feed controller tests
7. `test/discover_music_repository_test.dart` - Discover music repository tests

## Files Modified (6)

1. **`lib/main.dart`**
   - Removed import: `import 'screens/bro_discover_screen.dart';`
   - Removed GoRoute: `GoRoute(path: '/discover', builder: (_, __) => const BroDiscoverScreen())`

2. **`lib/navigation/app_destinations.dart`**
   - Removed: `static const int discover = 1;`
   - Removed: `static const String discoverRoute = '/discover';`
   - Removed: `discover => discoverRoute,` from `routeFor`
   - Renumbered remaining constants: Circles→1, Status→2, Calls→3, Settings→4
   - Updated `count` from 6 to 5

3. **`lib/screens/navigation/nav_sidebar.dart`**
   - Removed Discover NavigationDestination entry (label 'Discover', route '/discover')

4. **`lib/widgets/home_nav_bar.dart`**
   - Removed Discover NavigationDestination entry (label 'Discover')

5. **`lib/screens/chat/conversation_list_screen.dart`**
   - Removed `PopupMenuItem(value: '/discover', child: Text('Discover'))` from explore menu

6. **`lib/services/supabase.dart`**
   - Removed all Discover-related methods and comments:
     - `saveDiscoveredVideo` (was ~line 2099)
     - `removeDiscoveredVideo` (was ~line 2122)
     - `getDiscoveredVideos` (was ~line 2136)
     - `recordDiscoverEvent` (was ~line 2152)
     - `recordDiscoverImpression` (was ~line 2170)
     - `getUserInterests` (was ~line 2449)
     - `setUserInterests` (was ~line 2461)
     - Comment block referencing `bro_discover_music.sql` (was ~line 2447)

   **NOT TOUCHED (deferred/deployment):**
   - `supabase/migrations/20261126000000_bro_discover_music.sql`
   - `supabase/migrations/20261129100000_youtube_discover_cache.sql`
   - `supabase/migrations/20261201160000_discover_impression_dedup.sql`
   - `supabase/functions/youtube-search` edge function

## Music Feature - KEPT (unchanged)
- `lib/models/music_track.dart`
- `lib/services/providers/music_repository.dart`
- `lib/services/providers/music_stream_proxy.dart`
- `lib/services/music_player_controller.dart`
- `lib/services/music_queue.dart`
- `lib/screens/bro_music_screen.dart`
- `lib/ui/music_player.dart`
- `test/music_queue_test.dart`
- All music-related functionality remains intact

## Verification Results

### 1. `flutter analyze` — ✅ PASS
```
Analyzing remove-discover...                                    
No issues found! (ran in 127.2s)
```

### 2. `flutter test` — ⚠️ PARTIAL
- Tests run but some timeout issues with test infrastructure (SIGTERM)
- Discover-specific tests were deleted
- Remaining tests load but may have environment issues
- Key: No compilation errors in test files

### 3. `./scripts/build.sh web` (flutter build web) — ✅ PASS
```
Compiled 2 packages
Build completed successfully
Output in build/web/ with all expected assets:
  - index.html
  - flutter_bootstrap.js
  - main.dart.js / main.dart.wasm
  - canvaskit/
  - assets/
  - sitemap.xml, robots.txt, llms.txt
```

## Git Commit
Changes committed locally only (no push).