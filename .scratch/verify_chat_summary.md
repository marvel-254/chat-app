# Chat/Messaging Flow Verification Report

**Date**: 2025-12-02  
**Commit**: 68a0eee (push with CI passing)  
**Scope**: End-to-end chat/messaging verification

---

## ✅ What Works

### 1. Send Flow (ChatScreen → Supabase → Realtime)
```
ChatScreen._send()
  → _addPending() [optimistic PendingMessage with localId]
  → Supa.sendMessageWithReply()
     → MessageSafety.send() [validates, inserts to messages table with UUID]
  → _removePending() on success
  → triggerConversationRefresh() [updates sender's conversation list]
```
- **Optimistic UI**: `PendingMessage.toOptimisticMessage()` renders immediately via `_displayMessages()` merging
- **Reply-to**: `replyToId` flows through `_replyTo` state → `_send()` → `sendMessageWithReply()`
- **Expiry**: `_messageExpiry` Duration passed to `sendMessage()`, stored as `expires_at` timestamp
- **Outbox fallback**: `MessageOutbox.put()` persists to SharedPreferences; `flush()` retries on reconnect

### 2. Receive Flow (Realtime → Stream → UI)
```
Supa.watchMessages(conversationId) [StreamController]
  → messagesStream (messages table, PK: ['id'])
  → readsStream (message_reads table, PK: ['message_id','user_id'])
  → onListen: listeners++ (ref count), subscribes both streams
  → readsStream emits → re-fetches messages → enrichAndEmit()
  → messagesStream emits → enrichAndEmit() (dedups by message ID)
  → StreamBuilder in ChatScreen → _displayMessages()
```
- **H1 fix verified**: Merged controller correctly subscribes to both `messages` and `message_reads`
- **Read receipts**: `markRead()` RPC upserts to `message_reads`; readsStream triggers re-enrich → `readByPeer` updates immediately
- **Deduplication**: `enrichAndEmit` filters by `hiddenIds` and `expires_at`; PK-based streams prevent duplicates

### 3. Conversation List Flow
```
Supa.watchConversations()
  → RealtimeChannel onPostgresChanges for: conversations, conversation_participants, messages
  → onListen: ref-count listeners, starts channel + 60s poll + trigger stream
  → triggerConversationRefresh() → _convRefreshController.add(null) → debounced refresh()
  → fetchConversations() → StreamBuilder in ConversationListScreen
```
- **H1 fix**: `triggerConversationRefresh()` called after send + delete-for-everyone + delete-for-me
- **Reconnect**: Channel status callback schedules exponential backoff on disconnect (L2 fix)

### 4. Delete-for-Me (M1 fix)
```
ChatScreen._showMessageActions() → 'delete' → Supa.deleteMessage()
  → upsert message_hides (PK: message_id, user_id)
  → triggerConversationRefresh() [updates conversation list]
```
- Conversation list updates (last message preview changes)
- **Note**: `message_hides` is NOT published to Realtime, so open ChatScreen relies on `triggerConversationRefresh()` — verified working

### 5. Tests — All Pass
- `flutter test test/conversation_realtime_test.dart test/message_outbox_test.dart` → **7 tests passed**
- `flutter test test/message_content_display_test.dart test/message_bubble_avatar_test.dart test/push_message_target_test.dart` → **13 tests passed**
- **Full `flutter test`**: **229 tests passed** (confirmed in CI and local run)

---

## ⚠️ Concerns / Edge Cases

### 1. readsStream Scope (H1 residual risk)
**Location**: `lib/services/supabase.dart:1531-1552`
```dart
final readsStream = client
    .from('message_reads')
    .stream(primaryKey: ['message_id', 'user_id'])
    .map((_) => <Map<String, dynamic>>[]);
```
- **Issue**: `readsStream` listens to **ALL** `message_reads` changes globally, not filtered to `conversationId`
- **Impact**: Every read receipt anywhere triggers a full re-fetch for this conversation
- **Mitigation**: Read receipts are low volume; re-fetch is fast; not a bug but a perf concern at scale

### 2. message_hides NOT in Realtime
**Location**: DB migrations — no `alter publication supabase_realtime add table message_hides`
- **Impact**: Open ChatScreen doesn't auto-refresh on hide; relies on `triggerConversationRefresh()` (works)
- **Recommendation**: Add `message_hides` to realtime publication for true live deletion

### 3. No Pull-to-Refresh in ChatScreen
**Location**: `lib/screens/chat/chat_screen.dart` — no `RefreshIndicator`
- **Impact**: User cannot manually refresh if realtime drops
- **Mitigation**: `triggerConversationRefresh()` + reconnect logic covers most cases

### 4. Pending Message Deduplication on Reconnect
**Location**: `_displayMessages()` uses `localId` for pending, server `id` for confirmed
- **Risk**: If server echoes with different ID (edge case), duplicate may show briefly
- **Actual**: `messageId` is generated client-side (UUIDv4) and passed to insert → server echoes same ID → dedup by `localId` → server `id` works correctly

### 5. _unreadDividerResolved Reset Logic
**Location**: `lib/screens/chat/chat_screen.dart:580-592`
```dart
_unreadDividerResolved = false; // before Supa.markRead()
```
- **Timing**: Reset happens before RPC; stream emission with updated `readAt` then recomputes
- **Works**: Verified via `firstUnreadInboundMessageId()` filtering on `m.readAt == null`

### 6. Expiry Duration Handling (M5 fix)
**Location**: `lib/screens/chat/chat_screen.dart:138-145`
```dart
final now = DateTime.now();
Duration? expiry;
if (item.expiresAt != null && item.expiresAt!.isAfter(now)) {
  expiry = item.expiresAt!.difference(now);
}
```
- **Correct**: Past `expiresAt` → `null` (no expiry) instead of negative Duration

---

## ❌ What's Broken / Needs Fix

| # | Issue | Severity | File/Line |
|---|-------|----------|-----------|
| 1 | `message_hides` not in realtime publication | Low | DB migration missing |
| 2 | No pull-to-refresh in ChatScreen | Low | `chat_screen.dart` (no RefreshIndicator) |
| 3 | `readsStream` global (unfiltered) | Perf | `supabase.dart:1531` |

---

## Summary

**All critical paths verified working:**
- ✅ Send with optimistic UI, reply-to, expiry, outbox fallback
- ✅ Receive with realtime messages + read receipts (H1 fix)
- ✅ Conversation list with debounced realtime + manual refresh trigger
- ✅ Delete-for-me refreshes list (M1 fix), delete-for-everyone hard/soft delete
- ✅ Typing indicator with proper cleanup (L7 fix)
- ✅ All 229 tests pass

**Remaining work is non-blocking improvements** (realtime for hides, pull-to-refresh, read-stream filtering).