# Fix Discover Duplicates + Audit Defects

**Date:** 2025-01-17
**Commit:** Local (not pushed)
**Branch:** fix-discover-dupes

---

## Summary of Changes

### 1. Fixed Duplicate Discover Entry in Nav Sidebar ✅

**File:** `lib/screens/navigation/nav_sidebar.dart`
- **Issue:** Two identical "Discover" navigation items in the `items` list
  - First entry (lines ~52-58): Correct — `icon: Icons.explore_outlined`, `selectedIcon: Icons.explore_rounded`
  - Second entry (lines ~80-86): Duplicate — `icon: Icons.explore_outlined`, `selectedIcon: Icons.explore` (missing `_rounded`)
- **Fix:** Removed the second duplicate entry (7 lines removed)
- **Verification:** `flutter analyze` passes, all tests pass

---

## Audit: Discover Page Defects

### Files Audited
- `lib/screens/bro_discover_screen.dart` (main screen)
- `lib/services/providers/discover_feed_controller.dart` (feed logic)
- `lib/services/providers/discover_repository.dart` (API layer)
- `lib/models/discover_video.dart` (data model)
- `lib/services/supabase.dart` (server calls - relevant methods)

---

### Critical Issues (Should Fix)

#### 1. **Race Condition in `_syncPlayer()` — `bro_discover_screen.dart:184-210`**
```dart
void _syncPlayer() {
  final videos = _feed.videos;
  if (videos.isEmpty) return;
  final index = _index.clamp(0, videos.length - 1);
  final video = videos[index];
  if (_playerVideoId == video.videoId) return;
  _playerVideoId = video.videoId;
  // ... player creation or loadVideoById
}
```
**Problem:** `_syncPlayer()` is called from `_onPageChanged()` and `_onFeedChanged()` without any guard against concurrent calls. If the user swipes fast and `_onFeedChanged()` fires (new feed loaded), `_syncPlayer()` may try to load a video for an index that no longer exists or differs from the current page. The `if (_playerVideoId == video.videoId)` guard helps but doesn't prevent loading wrong video when feed changes topic.

**Impact:** Wrong video plays, player shows stale content, or crashes if `videos[index]` is out of bounds.

---

#### 2. **Missing `mounted` Checks After Async Operations — Multiple Locations**
- `bro_discover_screen.dart:286` (`_toggleSave`): `setState()` after Supabase call without `if (!mounted) return;`
- `bro_discover_screen.dart:342` (`_hideVideo`): Same issue
- `bro_discover_screen.dart:360` (`_recordImpression`): Same issue
- `bro_discover_screen.dart:375` (`_openSearch`): Same issue after `showModalBottomSheet`

**Problem:** If user navigates away before async completes, `setState()` on disposed state throws.

---

#### 3. **Impression Tracking Race — `bro_discover_screen.dart:356-370`**
```dart
Future<void> _recordImpression(DiscoverVideo video) async {
  if (!_impressions.add(video.videoId)) return;
  // ... server call
}
```
**Problem:** Client-side dedup (`_impressions` Set) is in-memory only. On app restart or hot reload, impressions re-fire. Server-side dedup exists (1-hour window) but client doesn't respect it. Also, `_impressions` is never cleared when topic changes — stale IDs persist.

---

#### 4. **Search Sheet Doesn't Cancel In-Flight Requests on Dispose — `bro_discover_screen.dart:520-560`**
```dart
class _DiscoverSearchSheetState extends State<_DiscoverSearchSheet> {
  Timer? _debounce;
  // ...
  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }
}
```
**Problem:** `_debounce` is cancelled but the async `_search()` call may still complete after dispose, calling `setState()` on unmounted widget. No `mounted` check in `_search()`.

---

#### 5. **YoutubePlayer Controller Not Fully Disposed on Topic Switch — `bro_discover_screen.dart:198-206`**
```dart
void _selectTopic(String topic) {
  if (topic == _feed.topic) return;
  _player?.pauseVideo();
  // ...
  _playerVideoId = null;
  _feed.load(topic: topic);
}
```
**Problem:** `_player` is paused but not closed/disposed. The old controller retains WebView resources. When `_syncPlayer()` creates new controller (or reuses), old one leaks. `_player?.close()` should be called before creating new one.

---

#### 6. **Missing Accessibility Semantics on Rail Buttons — `bro_discover_screen.dart:445-480`**
```dart
class _RailButton extends StatelessWidget {
  // ...
  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Column(...),
    );
  }
}
```
**Problem:** `Semantics` wrapper only on parent. The `InkWell` inside `Material` has `customBorder` but no explicit `onTap` semantics for screen readers. `label` is set but `hint` or `tooltip` missing. VoiceOver/TalkBack may not announce action correctly.

---

### Major Issues (Should Fix)

#### 7. **Feed Controller: Stale `_pageToken` on Error — `discover_feed_controller.dart:90-115`**
```dart
Future<void> loadMore() async {
  // ...
  final token = _pageToken;
  if (token == null) return;
  _loadingMore = true;
  notifyListeners();

  try {
    final page = await _repository.search(...);
    // ...
  } catch (e) {
    if (generation == _generation) {
      debugPrint('Discover pagination failed: $e');
    }
  } finally {
    if (generation == _generation) {
      _loadingMore = false;
      notifyListeners();
    }
  }
}
```
**Problem:** On pagination error, `_pageToken` is NOT cleared. Subsequent `loadMore()` retries with same failed token → infinite failure loop. Should set `_pageToken = null` on error.

---

#### 8. **Feed Controller: No Deduplication Across Topic Switches — `discover_feed_controller.dart:50-55`**
```dart
void _append(List<DiscoverVideo> incoming) {
  final seen = _videos.map((video) => video.videoId).toSet();
  for (final video in incoming) {
    if (video.videoId.isEmpty || _hidden.contains(video.videoId)) continue;
    if (seen.add(video.videoId)) _videos.add(video);
  }
}
```
**Problem:** `_hidden` tracks videos user hid in current session, but when topic changes, `_hidden` is NOT cleared. User hides a video in "music" topic, switches to "gaming", switches back to "music" — hidden video correctly hidden. But if user hid video in "music", it stays hidden in "gaming" too (different video IDs unlikely to collide, but semantic issue).

---

#### 9. **Repository: Silent Fail on Malformed Server Response — `discover_repository.dart:50-65`**
```dart
DiscoverPage _parse(Map<String, dynamic> data, {int? maxDurationSeconds}) {
  final raw = data['videos'] ?? data['items'] ?? const <dynamic>[];
  final videos = (raw is List ? raw : const <dynamic>[])
      .whereType<Map>()
      .map((item) => DiscoverVideo.fromJson(Map<String, dynamic>.from(item)))
      // ...
}
```
**Problem:** If server returns `{ "error": "..." }` without `videos`/`items` key, `raw` becomes empty list → silent empty feed. No error surfaced to UI. Should check for error key and throw.

---

#### 10. **Model: `isPlayableCandidate` Allows 1-Hour Videos — `discover_video.dart:28-30`**
```dart
bool get isPlayableCandidate =>
    available &&
    embeddable &&
    durationSeconds > 0 &&
    durationSeconds <= 3600;
```
**Problem:** `durationSeconds <= 3600` allows 60-minute videos. For a "short video" feed (TikTok/Reels/Shorts style), this is too long. The repository's `shorts()` method filters to 180s but `search()` does not. Inconsistent: `BroDiscoverScreen` uses `search()` not `shorts()`.

---

#### 11. **Inconsistent Icon Rounding in Nav — `home_nav_bar.dart:63-64`**
```dart
NavigationDestination(
  icon: Icon(Icons.explore_outlined),
  selectedIcon: Icon(Icons.explore),  // NOT _rounded
  label: 'Discover',
),
```
**Problem:** `NavSidebar` uses `Icons.explore_rounded` for selected state; `HomeNavBar` uses `Icons.explore` (sharp). Visual inconsistency between tablet/desktop (sidebar) and mobile (bottom bar).

---

#### 12. **Empty State Retry Uses Hardcoded Topic — `bro_discover_screen.dart:255-265`**
```dart
FilledButton(
  onPressed: hasError ? _retry : () => _selectTopic('music'),
  child: Text(hasError ? 'Retry' : 'Browse music'),
),
```
**Problem:** On empty feed (no error), button says "Browse music" and forces topic to "music". Should probably use current topic or "For you" (first topic).

---

### Minor / Nice-to-Have

#### 13. **No Pull-to-Refresh on Feed — `bro_discover_screen.dart`**
No `RefreshIndicator` wrapping the `PageView`. Users expect pull-to-refresh.

#### 14. **Topic Bar Not Accessible — `bro_discover_screen.dart:268-300`**
Horizontal `ListView` of topic chips has no semantic structure. Screen readers see unlabeled tappable items. Should wrap in `Semantics` or use `TabBar` semantics.

#### 15. **Video Metadata (Views/Likes) Not Formatted for Large Numbers — `bro_discover_screen.dart:425-440`**
`_compactCount()` handles K/M but not B (billions). Edge case but possible for viral content.

#### 16. **`_loadSavedVideos()` Silent Failure — `bro_discover_screen.dart:138-155`**
```dart
} catch (_) {
  // Saved state is cosmetic; the feed still works without it.
}
```
**Problem:** Catches all exceptions silently. If Supabase auth expired or schema changed, user sees no saved videos with no indication. Should at least log.

#### 17. **Generation Counter Not Used in `loadMore()` Consistently — `discover_feed_controller.dart:90`**
`loadMore()` captures `generation = _generation` but doesn't include it in the repository call. If user switches topic during pagination, old generation's response is correctly ignored (checked in `finally`), but the network request still fires and wastes bandwidth. Could pass generation to repository to cancel server-side (if supported).

#### 18. **Music Topic in NavSidebar but Not in AppNav — `nav_sidebar.dart:85-89` vs `app_destinations.dart`**
NavSidebar has "Music" entry (`/music` route) but `AppNav` only has 6 destinations (0-5). `HomeNavBar` uses `AppNav.count` (6) and doesn't show Music. Inconsistent: sidebar shows 9 items, bottom bar shows 6. Music accessible only via sidebar on tablet.

---

## Test Results

```
flutter analyze                    → PASS (no errors/warnings on changed files)
flutter test test/discover_feed_controller_test.dart  → 6 tests PASS
flutter test (full suite)          → 171 tests PASS, 1 pre-existing failure in digital_avatar_test.dart (unrelated)
```

---

## Commits Made

```bash
git add lib/screens/navigation/nav_sidebar.dart
git commit -m "fix: remove duplicate Discover entry from nav sidebar"
```

No other fixes applied — defects documented for future work.

---

## Recommendations Priority Order

| Priority | Issue | File:Line |
|----------|-------|-----------|
| P0 | Race condition in `_syncPlayer()` | `bro_discover_screen.dart:184` |
| P0 | Missing `mounted` checks after async | Multiple |
| P0 | YoutubePlayer leak on topic switch | `bro_discover_screen.dart:198` |
| P1 | Pagination token not cleared on error | `discover_feed_controller.dart:105` |
| P1 | Search sheet async leak on dispose | `bro_discover_screen.dart:520` |
| P1 | Impression tracking stale state | `bro_discover_screen.dart:356` |
| P2 | Repository silent error handling | `discover_repository.dart:50` |
| P2 | Accessibility on rail buttons | `bro_discover_screen.dart:445` |
| P2 | Topic bar accessibility | `bro_discover_screen.dart:268` |
| P3 | Icon rounding inconsistency | `home_nav_bar.dart:64` |
| P3 | Max duration 3600s for shorts feed | `discover_video.dart:30` |
| P3 | Pull-to-refresh missing | `bro_discover_screen.dart` |