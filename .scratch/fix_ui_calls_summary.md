# Fix UI/Calls/AI/Music/Lifecycle Bugs - Summary

## Fixed Bugs

### C2: `ai_chat_controller.dart:100-104` — `notifyListeners()` after dispose
**Fix**: Added `_disposed` guard flag and private `_notify()` method.
- Added `bool _disposed = false` field
- Added `@override dispose()` setting `_disposed = true`
- All `notifyListeners()` calls replaced with `_notify()` which checks `_disposed`
- Files: `lib/screens/chat/ai_chat_controller.dart`

### M6: `call_screen.dart:1464-1468` — Untracked Timer in dispose, possible double-dispose
**Fix**: Track the feedback dispose timer and add disposed guard.
- Added `Timer? _feedbackDisposeTimer` field
- Added `bool _feedbackDisposed = false` field
- Cancel existing timer in dispose before creating new one
- Guard `_feedback.dispose()` with `_feedbackDisposed` check
- Files: `lib/screens/call_screen.dart`

### M7: `main.dart:_pollIncoming` — Incoming call dialog pushed over lock screen
**Fix**: Final check for `_appLocked`/`_foreground` immediately before pushing dialog.
- Added guard: `if (!mounted || !_foreground || _appLocked) return;` right before `navigator.push(dialog)`
- Files: `lib/main.dart`

### L4: `music_player_controller.dart:89-110` — No concurrency guard for stream URL fetch
**Fix**: Added generation counter (`_playGeneration`) to track and ignore stale play requests.
- Increment `_playGeneration` at start of `_start()` and `_resume()`
- Check `generation != _playGeneration` after async `getStreamUrl`/`refreshStreamUrl`
- Only update `error.value` if generation matches
- Files: `lib/services/music_player_controller.dart`

### L5: `call_screen.dart:~1020-1100` — Double-invoke `_finish` on peer close
**Fix**: Added `_finishing` reentrancy guard.
- Added `bool _finishing = false` field
- Check `if (_finished || _finishing) return;` at start of `_finish()`
- Set `_finishing = true` before any async work
- Files: `lib/screens/call_screen.dart`

### L6: `call_screen.dart:_replaceCamera` — Camera stream leak when `_finished` flips mid-switch
**Fix**: Restructured stream acquisition with immediate cleanup on `_finished`.
- Moved `getUserMedia` outside try block with explicit null check
- Added early release: `if (_finished || stream == null) { if (stream != null) await _releaseStream(stream); return; }`
- Split `catchError` into try/catch for clearer control flow
- Files: `lib/screens/call_screen.dart`

### L7: `bro_discover_screen.dart:52-65` — Stale video auto-play on resume with wrong mute state
**Fix**: Re-sync player and re-apply mute state before `playVideo()` on resume.
- Call `_syncPlayer()` before resuming
- Re-apply `_muted` state: `player.mute()` or `player.unMute()`
- Files: `lib/screens/bro_discover_screen.dart`

## Verification
- `flutter analyze`: ✅ No errors
- `flutter test`: ✅ All tests pass

## Commits
Each bug fix committed separately with descriptive messages.