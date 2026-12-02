# Messaging / Real-Time / Data-Layer Bug Report

Read-only investigation of `lib/services/supabase.dart`, `message_safety.dart`,
`read_receipts.dart`, `reactions.dart`, `message_outbox.dart`,
`legacy_message_codec.dart`, `conversation_realtime.dart`, `circle_realtime.dart`,
`lib/screens/chat/chat_screen.dart`, `conversation_list_screen.dart`, and
`lib/models/*`.

---

## 1. [HIGH] Read receipts never update live for the sender

**File:** `lib/services/supabase.dart:1410` (`watchMessages`)

`watchMessages` builds its stream from:

```dart
client
    .from('messages')
    .stream(primaryKey: ['id'])
    .eq('conversation_id', conversationId)
    .order('created_at', ascending: true)
    .asyncMap(...)
```

The Realtime filter is only on the `messages` table. Read receipts arrive as
upserts to `message_reads` (via the `mark_messages_read` RPC on the peer's
device), but the stream never listens to `message_reads`, so the sender's
`readByPeer` flag (queried inside the `asyncMap` from `message_reads`)
only refreshes when:

- a new `messages` row appears, or
- the 60s fallback poll (`watchConversations`) triggers a refetch.

Migration `supabase/migrations/20261114000001_read_receipt_flow.sql` explicitly
publishes `message_reads` for Realtime "so the sender's watchMessages stream
picks up read-receipt changes live" — but the client stream never subscribes to
that table. Result: the blue double-check can be stale until the next message
or poll.

**Why it's a bug:** incorrect (stale) read-receipt state, a core chat UX
feature, directly contradicting the intended fix.

---

## 2. [MEDIUM] Hide-for-me does not refresh the messages stream

**File:** `lib/services/supabase.dart:1592` (`deleteMessage`) /
`chat_screen.dart:1301`

`deleteMessage` upserts a `message_hides` row:

```dart
await client.from('message_hides').upsert({...}, onConflict: 'message_id,user_id');
```

The hidden message is only filtered out client-side inside `watchMessages`'
`asyncMap` when a `messages` stream emission re-runs the enrichment. But
`message_hides` is not part of the Realtime subscription, so after a "Delete
for me" the bubble stays visible until another `messages` event or the 60s
poll. The sender expects the message to disappear immediately.

**Why it's a bug:** delete-for-me appears to fail; stale UI until unrelated
refresh.

---

## 3. [LOW/MEDIUM] Unread divider never recomputed

**File:** `lib/screens/chat/chat_screen.dart:553` (`_resolveUnreadDivider`)

```dart
if (_unreadDividerResolved || messages.isEmpty) return;
```

`_unreadDividerResolved` is set once and never reset, and `_unreadDividerId`
is never recomputed after the first `markRead`. On subsequent visits to the
same conversation (state preserved) or after new messages arrive post-first-
mark, the divider points at the originally-detected unread message, which may
already be read, or missing entirely.

**Why it's a bug:** the "New messages" divider renders at a stale/incorrect
position.

---

## 4. [LOW] Typing broadcast race — user_id nullable, channel may not exist

**File:** `lib/services/supabase.dart:1797` (`broadcastTyping`) and
`:1822` (`onTyping`)

- `onTyping` verifies participation asynchronously *then* subscribes the
  channel; `_send()` / `_onTypingChanged` can call `broadcastTyping` before
  the channel exists, so the broadcast is silently dropped.
- `broadcastTyping` sends `'user_id': currentUser?.id` (nullable), so a
  null-id typing event can reach peers who then ignore it (they require
  `userId == _peer.id`).

**Why it's a bug:** typing indicators intermittently fail to appear.

---

## 5. [LOW] `_selfTyping` not reset on programmatic clear

**File:** `lib/screens/chat/chat_screen.dart:578` (`_onTypingChanged`)

When `_ctrl.clear()` runs programmatically (e.g. after send), the empty-text
branch cancels the timer and broadcasts `false` only `if (_selfTyping)` — but
the branch that sets `_selfTyping = false` on the 2s `_typingTimer` may not
have fired yet. Combined with rapid re-typing, `_selfTyping` can stay `true`
and no `is_typing:false` is ever broadcast → peer sees an eternal typing
indicator.

**Why it's a bug:** perpetual false typing indicator for the peer.

---

## 6. [LOW] Outbox flush can pass a non-positive expiry

**File:** `lib/screens/chat/chat_screen.dart:142` / `message_outbox.dart:130`

```dart
expiry: item.expiresAt?.difference(DateTime.now()),
```

If a queued item's `expiresAt` is in the past (it was checked in
`MessageOutbox.flush` with `isBefore(now)` and removed — but a race between
the check and the send callback, or clock skew, can produce a
negative/zero `Duration`), `MessageSafety.send` ignores non-positive expiry
(`if (expiry != null && expiry > Duration.zero)`), so the message is sent with
no expiry at all — violating the user's disappearing-message setting.

**Why it's a bug:** an ephemeral message can be delivered as permanent.

---

## 7. [INFO] Reaction watch stream keyed on `id` of `message_reactions`

**File:** `lib/services/reactions.dart:57` (`watch`)

```dart
.from('message_reactions')
.stream(primaryKey: ['id'])
```

`message_reactions` has no `id` column in the migrations (PK is
`message_id,user_id,emoji`). If Supabase materializes any `id`, the primaryKey
mismatch can mis-track row identity across remote mutations.

**Why it's a bug:** potential missed/duplicated reaction updates on Realtime
(depends on server row identity).

---

## 8. [INFO] `watchError` closes broadcast controller without state

**File:** `lib/services/supabase.dart:1354` (`watchConversations` `refresh`)

```dart
if (!controller.isClosed) controller.addError(e);
```

A transient fetch failure emits an error into a broadcast stream; with no
error-handling listener, `StreamBuilder` surfaces the failure and the stream
stops while the underlying Realtime subscription stays alive. No retry beyond
the 60s poll.

**Why it's a bug:** flaky conversation list on transient DB errors.

---

## Most impactful

**Bug #1 — `lib/services/supabase.dart:1410` `watchMessages`:** the messages
stream subscribes only to `messages`, so `message_reads` upserts (peer marks
read) never re-emit the conversation — the sender's read-receipt state
(blue double-check) stays stale/incorrect until the next message insert or the
60s fallback poll.
