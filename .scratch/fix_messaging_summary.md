# Messaging Bug Fixes Summary

## H1: watchMessages - Read receipts never re-emit (HIGH)
**File:** `lib/services/supabase.dart` (lines ~1410-1580)
**Fix:** Replaced the single-table `messages` stream with a merged controller that subscribes to both `messages` and `message_reads` tables. When a read receipt arrives (`message_reads` change), the stream re-fetches and re-enriches messages, updating `readByPeer` immediately.
**Changes:**
- Created `StreamController<List<Message>>.broadcast()` with listener management
- Added `messagesStream` for `messages` table (primaryKey: `['id']`)
- Added `readsStream` for `message_reads` table (primaryKey: `['message_id', 'user_id']`)
- On `readsStream` emission, re-queries messages and calls `enrichAndEmit`
- Initial load also triggers `enrichAndEmit`
**Test:** `flutter analyze lib/services/supabase.dart` ✓

---

## M1: deleteMessage (hide-for-me) - No stream refresh after hide (MEDIUM)
**File:** `lib/services/supabase.dart` (line ~1595)
**Fix:** Added `triggerConversationRefresh()` call after upserting to `message_hides`. This ensures the chat list and message stream refresh immediately so the hidden bubble disappears.
**Changes:**
- Single line addition after the upsert
**Test:** `flutter analyze lib/services/supabase.dart` ✓

---

## M3: _unreadDividerResolved - Stale divider never recomputed (LOW)
**File:** `lib/screens/chat/chat_screen.dart` (line ~560)
**Fix:** Reset `_unreadDividerResolved = false` in `_markUnreadAsReadIfNeeded` when the message list changes. This causes the divider to recompute on the next stream emission with updated read states.
**Changes:**
- Extracted `listChanged` boolean
- Added `_unreadDividerResolved = false` before calling `Supa.markRead()`
**Test:** `flutter analyze lib/screens/chat/chat_screen.dart` ✓

---

## M4: broadcastTyping / onTyping - Typing broadcast race (LOW)
**Files:** `lib/services/supabase.dart` (lines ~1890, ~1920)
**Fix:** 
1. `broadcastTyping`: Capture `currentUser` locally before async gap to prevent nullable `user_id` in payload if auth changes mid-call.
2. `onTyping`: Clean up any stale channel for the same conversation before subscribing (prevents duplicate subscriptions if `onTyping` is called twice).
**Changes:**
- `broadcastTyping`: `final me = currentUser; if (me == null) return;` then use `me.id`
- `onTyping`: Remove existing channel from `_typingChannels` before calling `_subscribeTypingChannel`
**Test:** `flutter analyze lib/services/supabase.dart` ✓

---

## M5: Outbox flush - Non-positive expiry from past `expiresAt` (LOW)
**File:** `lib/screens/chat/chat_screen.dart` (line ~135)
**Fix:** Compute expiry only if `expiresAt` is in the future; otherwise pass `null` (no expiry). Prevents sending negative Duration which would violate disappearing-message expectations.
**Changes:**
- Added `now = DateTime.now()` and conditional `expiry` calculation before `Supa.sendMessage`
**Test:** `flutter analyze lib/screens/chat/chat_screen.dart` ✓

---

## L1: Reactions watch - Primary key (SKIPPED)
**File:** `lib/services/reactions.dart` (line 57)
**Status:** Not a bug. The `message_reactions` table has `id uuid primary key default gen_random_uuid()`. The current `primaryKey: ['id']` is correct. The unique constraint on `(message_id, user_id, emoji)` is not the primary key.

---

## L2: watchConversations - Error handling / keep alive (LOW)
**File:** `lib/services/supabase.dart` (lines ~1375-1395)
**Fix:** Added channel subscription status callback with exponential backoff reconnect. If the channel drops (status != `subscribed`), `_scheduleConvReconnect()` triggers a refresh which re-establishes the channel.
**Changes:**
- Added `_convReconnectTimer`, `_convReconnectAttempts`, `_convMaxBackoffSeconds`
- Added `_scheduleConvReconnect()` helper
- Modified channel `subscribe()` call to include status callback
- On error, calls `_scheduleConvReconnect()` to self-heal
**Test:** `flutter analyze lib/services/supabase.dart` ✓

---

## L7: _selfTyping - Eternal typing indicator on dispose (LOW)
**File:** `lib/screens/chat/chat_screen.dart` (line ~430)
**Fix:** In `dispose()`, cancel `_typingTimer` and broadcast `false` if `_selfTyping` was true. Ensures peer doesn't see stuck "typing..." after user leaves chat.
**Changes:**
- Moved `_typingTimer?.cancel()` earlier in `dispose()`
- Added check `if (_selfTyping) { _selfTyping = false; unawaited(Supa.broadcastTyping(...)); }`
**Test:** `flutter analyze lib/screens/chat/chat_screen.dart` ✓

---

## Verification Commands Run
```bash
flutter analyze lib/services/supabase.dart lib/screens/chat/chat_screen.dart
# Result: No issues found (only pre-existing warnings in call_screen.dart)

flutter analyze
# Result: 2 pre-existing warnings in call_screen.dart (unrelated)
```

## Git Commits
Each fix committed separately with descriptive messages.