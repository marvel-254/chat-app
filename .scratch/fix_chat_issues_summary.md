# Fix Chat Issues Summary

## Issues Fixed

### 1. Time Display (Timezone Issue)
**Problem**: Messages showed incorrect time because UTC timestamps from Supabase were displayed directly without converting to local time.

**Root Cause**: 
- `Message.createdAt` and other timestamps were parsed via `DateTime.parse()` which correctly handles ISO strings with 'Z' suffix (parsing as UTC)
- However, `_Bubble._fmtTime()` used `.hour`, `.minute` directly which returned UTC hours/minutes
- The `toLocal()` conversion was missing at parse time

**Changes Made** (`lib/models/profile.dart`):
- Added `.toLocal()` to all timestamp parsing in:
  - `Profile.fromJson` - `createdAt`, `updatedAt`, `lastSeenAt`
  - `Conversation.fromJson` - `createdAt`, `updatedAt`, `lastMessageAt`
  - `Message.fromJson` - `createdAt`, `readAt`, `expiresAt`, `pinnedAt`, `editedAt`
- Also updated `_Bubble._fmtTime()` in `lib/screens/chat/chat_screen.dart` to use `t.toLocal()` as a safety net

### 2. Media Sending (Stubbed Out)
**Problem**: Image/video/file sharing was completely disabled with a "temporarily unavailable" message.

**Root Cause**: 
- `_sendAttachment()` in `lib/screens/chat/chat_screen.dart` was a stub that only showed an error
- The upload infrastructure existed in `Supa.uploadAttachment()` (`lib/services/supabase.dart:1059`)

**Changes Made** (`lib/screens/chat/chat_screen.dart`):
- Implemented `_sendAttachment()` to:
  1. Call `Supa.uploadAttachment(widget.conversationId, bytes, name, mimeType)`
  2. Get returned attachment map with `kind`, `name`, `path`, `mime`, `size`
  3. Send message with content `attachment:<json>` using `Supa.sendMessage()`
  4. Auto-scroll to bottom on success
  5. Show friendly error message on failure

## Verification
- ✅ `flutter analyze` - No issues found
- Code compiles and follows existing style patterns

## Files Modified
1. `lib/models/profile.dart` - Added `.toLocal()` to all DateTime parsing
2. `lib/screens/chat/chat_screen.dart` - Fixed `_fmtTime()` and implemented `_sendAttachment()`