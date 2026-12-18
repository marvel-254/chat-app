# BRO Chat App - Code Review Report
**Date**: December 17, 2026
**Reviewer**: Autonomous Code Review Analysis

---

## Executive Summary

This report identifies UI/UX features in the BRO chat application that either lack corresponding backend/database support or have incomplete implementations. The analysis covered the Dart codebase in `lib/` and associated SQL migrations in `supabase/migrations/`.

---

## Features with Missing Backend Support

### 1. **Delete for Everyone** (Critical)
**Location**: `lib/screens/chat/chat_screen.dart:1454-1474`

**UI Feature**: Message action menu includes "Delete for everyone" option that allows users to delete messages within a 1-hour window for all participants.

**Backend Status**: ❌ **NOT IMPLEMENTED**

**Evidence**:
- UI code in `_showMessageActions()` shows a confirmation dialog and calls `Supa.deleteMessageForEveryone(message.id)` (line 1473)
- Analysis of all SQL migrations shows **no `delete_message_for_everyone` RPC function** exists
- The `message_hides` table (migration 20261113000000) only implements "delete for me" (hide-from-self)
- No `tombstone` or replacement-message mechanism exists in the database

**Impact**: Users can trigger the UI flow, see a confirmation dialog, but the backend call will fail silently or throw an error. The message will not actually be deleted for everyone.

**Required Backend Work**:
- Create `public.delete_message_foreveryone()` RPC function
- Implement either hard delete (within time window) or soft-delete with tombstone replacement
- Add appropriate RLS policies
- Add `deleted_for_everyone` or use `content` replacement with deleted message placeholder

---

### 2. **GIF Sharing** (Temporarily Unavailable)
**Location**: `lib/screens/chat/chat_screen.dart:1697-1699`

**UI Feature**: GIF attachment button in the attach sheet opens a GIF picker.

**Backend Status**: ⚠️ **WORK-IN-PROGRESS / UNAVAILABLE**

**Evidence**:
```dart
Future<void> _showGifPicker() async {
  _unsupported('GIF sharing is temporarily unavailable.');
}
```

**Impact**: The UI shows a GIF attachment option that does nothing. Users get a "temporarily unavailable" message when they try to use it.

**Required Backend Work**:
- Implement Giphy API integration (API key already in code at line 6636)
- Add message format support for GIFs
- Consider storage for downloaded GIFs

---

## Features with Partially Implemented Backend

### 3. **Forward Messages**
**Location**: `lib/screens/chat/chat_screen.dart:1818-1837`

**UI Feature**: Message action menu has "Forward" option that opens a conversation picker.

**Backend Status**: ✅ **IMPLEMENTED** (Hardened)

**Evidence**:
- Database column `forward_from_id` added in migration `20261222000000_forward_messages.sql`
- RPC `public.forward_message()` exists in `20261222000000_forward_messages.sql` and hardened in `20261223000000_forward_message_hardening.sql`
- Dart code calls `Supa.forwardMessage()` which invokes the RPC

**Status**: Fully functional. The hardening migration fixed security issues where the original RPC accepted `p_sender_id` from the client.

---

### 4. **Polls** ✅ FULLY IMPLEMENTED
**Location**:
- Composer: `lib/screens/chat/chat_screen.dart:5200-5491` (`_PollComposerSheet`)
- Display: `lib/screens/chat/chat_screen.dart:3682-3904` (`_PollContent`)

**UI Feature**: Complete poll creation and voting in chat with:
- Question input (max 160 chars)
- 2-10 options (max 80 chars each)
- Multiple answers toggle
- Expiration duration selector (1 day, 1 week, 30 days, never)
- Vote/unvote interaction
- Real-time results with progress bars and vote counts
- Total vote counter

**Backend Status**: ✅ **IMPLEMENTED**

**Evidence**:
- Tables: `public.polls`, `public.poll_options`, `public.poll_votes` (migration `20261220000000_polls.sql`)
- RPCs: `create_poll`, `vote_poll`, `get_poll_results`
- Full Dart implementation for creation, display, and voting

**Status**: Fully functional end-to-end.

---

### 5. **Message Edit History**
**Location**: `lib/screens/chat/chat_screen.dart:1268-1360`

**UI Feature**: View edit history of a message.

**Backend Status**: ⚠️ **PARTIALLY IMPLEMENTED**

**Evidence**:
- Database table `public.message_edit_history` exists (migration `20261113000001_edit_history.sql`)
- RPC `Supa.fetchEditHistory()` calls `client.from('message_edit_history')`
- UI shows edit history dialog with previous and new content

**Status**: Database and read operations exist, but the **edit recording trigger is missing** from the provided migrations. The `message_edit_history` table has insert policies but there's no trigger on `messages` table to automatically populate it when messages are edited.

**Required**: Add a trigger on `messages` table UPDATE to record edits to `message_edit_history`.

---

## Features with Complete Backend Support

### 6. **Reactions**
**Location**: Multiple files

**Backend Status**: ✅ **IMPLEMENTED**

**Evidence**:
- Table `public.message_reactions` (migration `20261107000000_reactions_and_reply.sql`)
- Dart class `Reactions` in `lib/services/reactions.dart`
- Realtime support via Supabase Realtime publication

---

### 7. **Read Receipts**
**Location**: `lib/services/read_receipts.dart`, supabase.dart

**Backend Status**: ✅ **IMPLEMENTED**

---

### 8. **Message Replies**
**Location**: `lib/screens/chat/chat_screen.dart:1426-1432`

**Backend Status**: ✅ **IMPLEMENTED**

**Evidence**:
- Column `reply_to_id` in `public.messages` table (migration `20261107000000_reactions_and_reply.sql`)
- Inline reply preview UI

---

### 9. **Disappearing Messages**
**Location**: `lib/screens/chat/chat_screen.dart:277-310`

**Backend Status**: ✅ **IMPLEMENTED**

**Evidence**:
- Column `message_expiry` in `conversations` table
- Trigger `set_message_expires_at()` (migrations `20261201120000_server_side_message_expiry.sql`, `20261215120000_fix_message_expiry_trigger.sql`)
- Cleanup job `delete_expired_messages()` (migration `20261201000000_schedule_expired_message_cleanup.sql`)

---

### 10. **Message Pinning**
**Location**: `lib/screens/chat/chat_screen.dart:1386-1395`

**Backend Status**: ✅ **IMPLEMENTED**

**Evidence**:
- Column `pinned_at` in `public.messages` table
- RPC `public.pin_message()` (migration `20261113000000_bug_bounty_hardening.sql`)
- Five-pin limit enforced in RPC

---

### 11. **Scheduled Messages**
**Location**: `lib/screens/chat/chat_screen.dart:631-1695`

**Backend Status**: ✅ **IMPLEMENTED**

**Evidence**:
- Table `public.scheduled_messages` (migration `20261114030000_scheduled_messages.sql`)
- Scheduled dispatch via pg_cron
- Full UI and backend implementation

---

## Other Observations

### 12. **Account Deletion**
**Location**: `lib/services/supabase.dart:288-304`

**Backend Status**: ✅ **IMPLEMENTED**

**Evidence**:
- RPC `delete-account` function exists and is called
- Cloud storage cleanup handled via `_storagePost('/delete-account-data')`

---

## Summary Table

| Feature | UI Implemented | Backend Implemented | Status |
|---------|---------------|---------------------|--------|
| Delete for everyone | ✅ | ❌ | **BROKEN** |
| GIF sharing | ✅ | ❌ | **DISABLED** |
| Forward messages | ✅ | ✅ | Working |
| Polls | ✅ | ✅ | Working |
| Message edit history | ✅ | ⚠️ Partial | **INCOMPLETE** |
| Reactions | ✅ | ✅ | Working |
| Read receipts | ✅ | ✅ | Working |
| Message replies | ✅ | ✅ | Working |
| Disappearing messages | ✅ | ✅ | Working |
| Message pinning | ✅ | ✅ | Working |
| Scheduled messages | ✅ | ✅ | Working |
| Account deletion | ✅ | ✅ | Working |

---

## Recommendations

### High Priority
1. **Delete for Everyone**: Must implement `delete_message_for_everyone` RPC with proper RLS. Consider two modes:
   - Hard delete (within 1 hour for sender)
   - Soft delete with tombstone content replacement (after 1 hour)

### Medium Priority
2. **Edit History Trigger**: Add database trigger to automatically record message edits to `message_edit_history` table.

### Low Priority
3. **GIF Sharing**: Can be enabled once backend Giphy integration is complete.

---

## Work-in-Progress Notes

The user mentioned opencode is working on current known issues. The latest migration (`20261225000000_livekit_quota_settlement.sql`) is from December 25, 2026, suggesting recent work on LiveKit call quota management. The analysis assumes all migrations are applied to the database.

---

*Report generated by autonomous code review. No code changes were made during this analysis.*