# BRO Chat — Offline Handling Audit

**Date**: December 17, 2026
**Scope**: How BRO handles offline mode, connectivity monitoring, message queuing, and user-facing offline states

---

## Executive Summary

| Layer | Status | Implementation |
|-------|--------|-----------------|
| **Connectivity Monitoring** | ✅ Implemented | `ConnectionMonitor` with 6s HTTP probe |
| **Offline Banner UI** | ✅ Implemented | `OfflineBanner` in app scaffold |
| **Message Outbox (Retry)** | ✅ Implemented | `MessageOutbox` persists to `shared_preferences` |
| **Pending Message Queue** | ✅ Implemented | `PendingMessage` lifecycle: sending → sent/failed → queued |
| **Optimistic UI** | ✅ Implemented | Outbox-driven optimistic messages in chat |
| **Conversation List (Offline)** | ⚠️ Partial | Realtime stream lost when offline; last known state shown |
| **Media Attachments (Offline)** | ⚠️ Partial | Images cached by Flutter; other media requires network |
| **Draft Persistence** | ✅ Implemented | Saved to `conversation_participants.draft` |

**Verdict: Robust offline message retry is implemented. Gaps exist in cached conversation state and media caching.**

---

## 1. Connectivity Monitoring — ✅ Implemented

### `ConnectionMonitor` (`connection_monitor.dart`)

```dart
class ConnectionMonitor {
  static final ValueNotifier<bool> isOnline = ValueNotifier<bool>(true);

  // Checks wifi/mobile/ethernet, debounces 3s, then HTTP probe
  static Future<void> start() {
    Connectivity().onConnectivityChanged.listen(_handleConnectivityChange);
    _reconcileNow();
  }

  // Uses HTTP GET to /rest/v1/ with 6s timeout
  // Any response (200-599) counts as reachable
  static Future<bool> _isReachable() async {
    await client.get(Uri.https(host, '/rest/v1/'))
        .timeout(const Duration(seconds: 6));
    return true;  // Any response = reachable
  }
}
```

**Strategy**:
- ✅ Listens to `Connectivity().onConnectivityChanged`
- ✅ Debounces 3s before applying state change
- ✅ HTTP probe against Supabase URL (not just network interface check)
- ✅ 6s timeout for probe
- ✅ `ValueNotifier<bool>` for reactive UI binding

---

## 2. Offline Banner UI — ✅ Implemented

### `OfflineBanner` (`states.dart` lines 518-580)

```dart
class OfflineBanner extends StatelessWidget {
  return ValueListenableBuilder<bool>(
    valueListenable: ConnectionMonitor.isOnline,
    builder: (context, online, _) {
      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: online
          ? const SizedBox.shrink(key: ValueKey('offline-banner-hidden'))
          : SizedBox(
              key: ValueKey('offline-banner-visible'),
              child: Material(
                color: scheme.errorContainer,  // Red tint
                child: Container(
                  height: 44,
                  child: Row(
                    children: [
                      Icon(Icons.cloud_off, size: 16),
                      Text("You're offline right now."),
                    ],
                  ),
                ),
              ),
            ),
      );
    },
  );
}
```

**Behavior**:
- ✅ App bar area, 44px height, error container color
- ✅ Slides in/out with 250ms animation
- ✅ Shows "You're offline right now." with cloud-off icon
- ✅ Auto-dismisses when `isOnline` becomes true
- ✅ Only shown when offline; never displaces content when online

---

## 3. Message Outbox — ✅ Implemented

### `MessageOutbox` (`message_outbox.dart`)

```dart
class MessageOutbox {
  static const _storageKey = 'bro.message_outbox.v1';
  static final Map<String, PendingMessage> _items = {};

  static Future<void> put(PendingMessage item) async {
    _items[item.localId] = item;
    await _persist();
  }

  static Future<void> flush(
    Future<void> Function(PendingMessage item) send, {
    required String senderId,
    required bool Function() isSenderActive,
  }) async {
    // Iterates queued/failed messages, calls send(), removes on success
    // On failure: item.status = 'failed', retryCount += 1
  }
}
```

**Storage**: `SharedPreferences` as JSON array under `bro.message_outbox.v1`

### `PendingMessage` Lifecycle

```
sending → sent     (server echoed row back)
        → failed  (network or server error)

failed  → queued  (on reconnect)
queued   → sending (on flush)
sent     → (terminal)
```

**Retry Logic**:
- ✅ Status transitions explicitly managed
- ✅ `retryCount` increments on failure
- ✅ Expired messages auto-removed (`expiresAt.isBefore(DateTime.now())`)
- ✅ 24-hour default expiry for queued messages
- ✅ Prevents stale messages from persisting forever

---

## 4. Pending Message UI

### In `ChatScreen`

**Failed Message Retry**:
- ✅ Failed messages show error state in bubble
- ✅ Long-press → "Retry" action available
- ✅ Retry calls `MessageOutbox.flush()`

**Pending Message Display**:
- ✅ `toOptimisticMessage()` converts `PendingMessage` → `Message`
- ✅ Renders with pending status indicator
- ✅ Stacked under real messages

---

## 5. Draft Persistence — ✅ Implemented

### `Supa` Service

**`saveDraft()`:**
```dart
await supabase
  .from('conversation_participants')
  .update({'draft': draft})
  .eq('conversation_id', conversationId)
  .eq('user_id', userId);
```

**`loadDraft()`:**
```dart
final result = await supabase
  .from('conversation_participants')
  .select('draft')
  .eq('conversation_id', conversationId)
  .eq('user_id', userId)
  .maybeSingle();
return result?['draft'] as String?;
```

**Behavior**:
- ✅ Draft survives app restart
- ✅ RLS enforces only participant can read/write

---

## 6. Realtime Subscription (Offline Impact)

### `Supa.watchMessages`

```dart
late final RealtimeChannel _channel = supabase.channel(topic);
_channel.on<Map<String, dynamic>>(
  BroadcastEventOptions(event: '*'),
  callback: (payload) { /* ... */ },
);
```

**When offline**:
- ❌ Realtime channel disconnects
- ✅ Messages stop streaming in
- ✅ Last known messages remain visible
- ✅ Draft text still editable (local)

**Recovery on reconnect**:
- ✅ `_reconnectWithBackoff()` re-subscribes
- ✅ Exponential backoff (1s → 2s → 4s ... 32s max)
- ✅ Re-fetches conversations to catch missed messages
- ✅ Triggers `triggerConversationRefresh()`

---

## 7. Offline Gaps

| Feature | Offline Behavior | Gap |
|---------|-----------------|-----|
| **Conversation list** | Last known state shown | ❌ Not cached locally |
| **Message list** | Last known state shown | ❌ Not cached locally |
| **Drafts** | ✅ Still editable | Complete |
| **Pending messages** | ✅ Queued for retry | Complete |
| **Voice notes** | ✅ Recorded locally | Complete |
| **Attachments (images)** | ✅ Flutter image cache | Complete |
| **Attachments (video/doc)** | ❌ Need network for URL | Partial |
| **Reactions** | ❌ Queued implicitly | Partial |
| **Read receipts** | ⚠️ Queued locally | Partial |

---

## 8. Error Handling

### Network Error Messages (`ui/errors.dart`)

```dart
if (message.contains('network') || message.contains('fetch')) {
  return "Can't reach BRO right now. Check your connection and try again.";
}

if (message.contains('failed host lookup') ||
    message.contains('connection refused')) {
  return "Can't reach BRO right now. Check your connection and try again.";
}
```

**User-facing errors are friendly and actionable.**

---

## 9. Flush Trigger

### Where `flush()` is Called

1. **On Conversation Open** (`chat_screen.dart`):
   ```dart
   onSend: (content) async {
     await MessageOutbox.put(pendingMessage);
     await MessageOutbox.flush(_doSend, senderId: senderId, isSenderActive: () => _mounted);
   }
   ```

2. **On Reconnect** (`Supa.watchConversations`):
   - Exponential backoff calls `flush()` after reconnect

3. **On App Resume**:
   - Calls `flush()` when coming back from background

---

## 10. File Locations

| File | Purpose | Lines |
|------|--------|-------|
| `connection_monitor.dart` | Network monitoring + HTTP probe | 93 |
| `message_outbox.dart` | Durable queue for failed messages | 129 |
| `pending_message.dart` | Message model with lifecycle state | 123 |
| `states.dart` | `OfflineBanner` UI component | 518-580 |
| `errors.dart` | Friendly error messages | Multiple |

---

## 11. Summary Table

| Offline Feature | UI | Backend | Database | Status |
|----------------|-----|---------|----------|--------|
| Connectivity Banner | ✅ Red banner + "offline" | ✅ HTTP probe | N/A | Complete |
| Pending Message Queue | ✅ Optimistic + failed state | ✅ `MessageOutbox` | ✅ `shared_preferences` | Complete |
| Message Retry on Reconnect | ✅ `flush()` on reconnect | ✅ Exponential backoff | ✅ `retry_count` | Complete |
| Conversation List | ⚠️ Last known state | ❌ Not cached | ⚠️ No local DB | Gap |
| Message List | ⚠️ Last known state | ❌ Not cached | ⚠️ No local DB | Gap |
| Draft Persistence | ✅ Auto-save draft | ✅ Auto-load draft | ✅ `conversation_participants.draft` | Complete |
| Media Caching | ⚠️ Image only | N/A | ⚠️ Flutter's cache | Partial |
| Read Receipts Offline | ⚠️ Not sent | ❌ No queue | ❌ None | Gap |

---

## Verdict

**Online message queue and retry are production-ready.** BRO handles offline elegantly:
- Failed messages persist across app restarts
- Network probe ensures accurate connectivity state
- Exponential backoff prevents thundering herd on reconnect

**The gap is local caching of conversation/message state.** If a user opens the app offline with no prior data, they see nothing. There's no local SQLite/Drift cache of conversations like Signal/Telegram have.

**Missing for true offline-first:**
1. Local SQLite/Drift cache of conversations and messages
2. Pending read receipts queue
3. Pending reactions queue
4. Attachment pre-fetching for offline viewing

---

*Report generated by autonomous analysis. No code changes made.*