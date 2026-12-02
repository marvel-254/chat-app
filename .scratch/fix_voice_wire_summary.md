# Voice Notes — Wire Up the Recording Flow

## What changed

Single file edited: `lib/screens/chat/chat_screen.dart` (commit `93d4178` on `voice-wire`, not pushed).

### 1. Import
Added `import '../../services/voice_note_send.dart';` to bring in `VoiceNoteOutcome` and `voiceNotePendingMessage`.

### 2. `_openVoiceNote()` — replaced the stub
The stub (`if (kIsWeb) return; _unsupported(...)`) was rewritten to run the full recording + outbox flow, mirroring the text `_send()` method:

1. `if (kIsWeb) return;` — web remains unsupported.
2. `showDialog<VoiceNoteOutcome>` launching `_VoiceNoteDialog(conversationId: widget.conversationId)`.
3. Early return when the dialog is dismissed (`outcome == null`), the recording failed (`!outcome.isSuccess`), or the widget is unmounted.
4. Identity guard copied from `_send()`: `senderId == null || Supa.currentUser?.id != senderId → return`.
5. Build the pending message via `voiceNotePendingMessage(outcome:, conversationId:, senderId:, localId: Uuid().v4(), now:, expiry: _messageExpiry)`.
6. `await _addPending(pending)` — optimistic local row + durable `MessageOutbox` put.
7. `await Supa.sendMessage(widget.conversationId, pending.content, expiry: _messageExpiry, expectedSenderId: senderId)`.
8. On success: `_removePending(localId)` then `Supa.triggerConversationRefresh()` (with the same re-check of the sender identity as `_send()`).
9. On error: `_markPendingFailed(pending)` plus `_unsupported(friendlyErrorMessage(e, fallback: ...))` shown only when the sender is still the active user (matches `_send()`).

The old `_allowLegacyMessaging()` gate / `LegacyMessaging` class no longer exist on `main` and were not used. `_VoiceMessage`, `_VoiceNoteDialog`, services, and `lib/models/profile.dart` were left untouched.

## Verification
- `dart format lib/screens/chat/chat_screen.dart` — clean (only formatted the new code plus trivially removed trailing whitespace on two adjacent comment lines).
- `flutter analyze` (whole project) — **No issues found**.
- `flutter test test/voice_note_codec_test.dart test/voice_note_send_test.dart` — **All tests passed** (11/11).

## Notes
- No push performed (local commit only).
- The result flushes through the same `Supa.sendMessage` path used by `_send()` and by `_flushOutbox()`, so offline/retry behavior is consistent with text sends.
