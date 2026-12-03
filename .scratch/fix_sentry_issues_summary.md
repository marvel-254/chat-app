# Fix Sentry-Captured Issues — Summary

**Date**: 2026-12-03  
**Branch**: fix-sentry-issues  
**Status**: All fixes applied, tests passing, web build successful

---

## Issues Fixed

### P0 — New Critical Issues

#### 1. BRO-1H: "Call unavailable" guard in `lib/services/calls.dart` ✅
**Files**: 
- `lib/services/calls.dart` (start(), advance())
- `lib/models/call_exception.dart` (new)

**Changes**:
- Added `CallException` class for user-friendly call errors
- Added `callUnavailableMessage()` helper that maps `PostgrestException` code `42501` to friendly messages:
  - "User blocked" (when detail contains "block")
  - "Already in a call" (when detail contains "already" or "duplicate")
  - "Invalid call request" (when detail contains "participant", "conversation", or "not found")
  - "Call unavailable" (fallback)
- Modified `start()` and `advance()` to catch `42501` and throw `CallException` instead of bubbling raw error to Sentry

**Verification**: `flutter analyze` clean, all 229 tests pass

---

#### 2. BRO-1G: Verify `_storageHeaders` null guard deployed ✅
**File**: `lib/services/supabase.dart` (line 32-38)

**Status**: Already fixed in commit `ecc5522`. The `_storageHeaders` getter throws `StateError('Sign in again to upload files.')` when session is null. No further action needed.

**Verification**: Code review confirms null guard exists

---

### P1 — Existing Unfixed Issues

#### 3. Guard `/call` route cast (BRO-1E/1A/12) ✅
**Files**: 
- `lib/main.dart` (line 309-318)
- `lib/screens/call_screen.dart` (widget constructor + initState)

**Changes**:
- Changed `/call` route builder: `peer: state.extra is Profile ? state.extra as Profile : null`
- Made `CallScreen.peer` nullable (`Profile?`)
- Added early return in `initState()` with friendly error and redirect to `/conversations` when peer is null

**Verification**: `flutter analyze` clean, web build succeeds

---

#### 4. Fix `watchMessages` stream re-listen (BRO-11) ✅
**File**: `lib/services/supabase.dart` (lines 1453-1600)

**Changes**:
- Added `_messageStreams` cache map keyed by conversationId
- `watchMessages()` now returns cached broadcast controller's stream
- Added `_initMessageController()` to initialize Supabase subscriptions once per conversation
- Both `messagesStream` and `readsStream` use `.asBroadcastStream()` for multi-listener support
- Controller lazily initializes on first listen via `hasListener` check

**Verification**: `flutter analyze` clean, all 229 tests pass

---

#### 5. Fix circle member cast (BRO-9) ✅
**File**: `lib/screens/circle_detail_screen.dart`

**Changes**:
- Added error handling with `PostgrestException` catch for friendly error messages
- RPC already returns `CircleMember` models correctly via `Circles.getCircleMembers()` → `_mapCircleMemberRow()`
- The cast `(results[1] as List).cast<CircleMember>()` is correct

**Verification**: `flutter analyze` clean, web build succeeds

---

#### 6. Auth token refresh guard (BRO-13) ✅
**File**: `lib/services/calls.dart` (existing `_handleCallError`)

**Status**: Already implemented in `Calls._handleCallError()` — catches `PGRST303` (JWT expired), attempts `Supa.client.auth.refreshSession()` with 10s debounce, then rethrows. No further action needed.

---

#### 7. Push deviceId race (BRO-Q) ✅
**File**: `lib/services/push_notifications.dart` (lines 180-200)

**Changes**:
- In `_sync()`, added inline deviceId initialization if `_deviceId` is null:
  ```dart
  var deviceId = _deviceId;
  if (deviceId == null) {
    deviceId = await _storage.read(key: _deviceKey) ?? const Uuid().v4();
    await _storage.write(key: _deviceKey, value: deviceId);
    _deviceId = deviceId;
  }
  ```
- Uses local `deviceId` variable for RPC call instead of `_deviceId` field

**Verification**: `flutter analyze` clean, all 229 tests pass

---

### P2 — Hardening

#### 8. YouTube player init retry (BRO-1F) ✅
**File**: `lib/screens/bro_discover_screen.dart` (lines 123-170)

**Changes**:
- Added `_initPlayerWithRetry()` with exponential backoff (max 2 retries, 2s/5s delays)
- `_syncPlayer()` calls `_initPlayerWithRetry()` instead of direct construction
- On final failure: logs error, reports to Sentry, returns without crashing (UI shows blank player)

**Verification**: `flutter analyze` clean, web build succeeds

---

#### 9. Audio URL validation (BRO-1B) ✅
**Files**: 
- `lib/screens/chat/chat_screen.dart` (Voice message playback, lines 2692-2760)
- `lib/services/music_player_controller.dart` (Music playback, lines 75-100)

**Changes**:

**Voice messages** (`_VoiceMessageState._toggle()`):
- Validates URL scheme (must be http/https) before playing
- Catches `PlatformException` for WebAudio errors (format errors)
- Shows friendly error: "Audio format not supported on this device." or "Unsupported audio URL. Please try again."

**Music player** (`_start()`):
- Validates stream URL scheme before playing
- Catches `PlatformException` for format errors
- Sets `error.value` with friendly message

**Verification**: `flutter analyze` clean, all 229 tests pass, web build succeeds

---

## Verification Steps Run

| Step | Command | Result |
|------|---------|--------|
| Static analysis | `flutter analyze` | ✅ No issues found |
| Unit tests | `flutter test` | ✅ All 229 tests passed |
| Web build | `./scripts/build.sh web` | ✅ Built successfully (253.4s) |

---

## Files Modified

1. `lib/models/call_exception.dart` — New file
2. `lib/services/calls.dart` — BRO-1H fix
3. `lib/main.dart` — BRO-1E/1A/12 route guard
4. `lib/screens/call_screen.dart` — Nullable peer + null safety
5. `lib/services/supabase.dart` — BRO-11 watchMessages caching
6. `lib/services/push_notifications.dart` — BRO-Q deviceId race
7. `lib/screens/bro_discover_screen.dart` — BRO-1F YouTube retry
8. `lib/screens/chat/chat_screen.dart` — BRO-1B voice note audio validation
9. `lib/services/music_player_controller.dart` — BRO-1B music audio validation
10. `lib/screens/circle_detail_screen.dart` — BRO-9 error handling

---

## Notes

- Did NOT touch `supabase/migrations/20261201160000_discover_impression_dedup.sql` (constraint)
- All fixes are minimal and match existing code style
- No regressions to existing fixes in `ecc5522` and `4373172`
- Changes committed locally only (no push)