# BRO Chat — Voice Notes Audit

**Date**: December 17, 2026
**Scope**: Voice note recording, uploading, playback, storage, and backend integration

---

## Executive Summary

| Aspect | Status | Notes |
|-------|--------|-------|
| **Native Voice Recording** | ✅ **Fully Implemented** | Uses `record` package, mic permission, 60s limit |
| **Native Voice Upload** | ✅ **Fully Implemented** | Uploads via `Supa.uploadAttachment()`, enters outbox |
| **Native Voice Playback** | ✅ **Fully Implemented** | Waveform, seek, speed control (1x/1.5x/2x) |
| **Web Voice Recording** | ❌ **Not Implemented** | `web_voice_note.dart` stub returns `unsupportedPlatform` |
| **Backend Storage** | ✅ **Fully Implemented** | Stored in `chat-files` bucket as `audio/m4a` |
| **Message Format** | ✅ **Fully Implemented** | `voice:{<path>}` JSON format |
| **Realtime Sync** | ✅ **Fully Implemented** | Via `watchMessages()` stream |

**Verdict: Native voice notes are production-ready. Web support is completely missing.**

---

## 1. Native Implementation (Android/iOS) — ✅ Complete

### Recording Flow (`voice_note.dart`)

```dart
static Future<VoiceNoteFailure?> start() async {
  if (kIsWeb) return WebVoiceNoteService.start();

  final status = await Permission.microphone.request();
  if (status != PermissionStatus.granted) {
    return VoiceNoteFailure.permissionDenied;
  }

  try {
    await _recorder.stop();  // Cancel any previous
    await _recorder.start(const RecordConfig(), path: _tmpPath);
    return null;  // Success
  } catch (_) {
    return VoiceNoteFailure.recorderUnavailable;
  }
}
```

**Checks**:
- ✅ Microphone permission requested via `permission_handler`
- ✅ Recorder instance reused (singleton `_recorder`)
- ✅ Previous recording stopped to prevent overlaps
- ✅ `RecordConfig()` uses default (no explicit encoder)

### Upload Flow (`stopAndUpload`)

```dart
static Future<VoiceNoteOutcome> stopAndUpload(String conversationId) async {
  if (kIsWeb) return WebVoiceNoteService.stopAndUpload(conversationId);

  final path = await _recorder.stop();  // Returns temp file path
  final file = File(path);
  final bytes = await file.readAsBytes();

  // Size check: 20MB max
  if (isVoiceNoteTooLarge(bytes.length)) {
    return VoiceNoteOutcome.failed(VoiceNoteFailure.tooLarge);
  }

  // Session validation
  final owner = Supa.currentUser?.id;
  if (owner == null) {
    return VoiceNoteOutcome.failed(VoiceNoteFailure.sessionChanged);
  }

  // Optimistic ID for outbox
  final messageId = _uuid.v4();

  // Upload to Supabase storage
  final attachment = await Supa.uploadAttachment(
    conversationId,
    bytes,
    '$messageId.m4a',
    'audio/m4a',
  );

  final objectPath = attachment['path'] as String?;
  if (objectPath == null || objectPath.isEmpty) {
    return VoiceNoteOutcome.failed(VoiceNoteFailure.uploadFailed);
  }
  return VoiceNoteOutcome.success(objectPath);
}
```

**Checks**:
- ✅ File size validation (20MB max)
- ✅ Session ownership check (2x)
- ✅ Uploads to `chat-files` bucket with UUID naming
- ✅ MIME type set to `audio/m4a`
- ✅ Returns success with object path for outbox

### Message Format (`voice_note_codec.dart`)

```dart
String encodeVoiceNoteContent(String objectPath) =>
  'voice:${jsonEncode({'path': objectPath, 'mime': 'audio/m4a'})}';
```

Result: `voice:{"path":"<uuid-.m4a>","mime":"audio/m4a"}`

**Checks**:
- ✅ Format verified by `decodeVoiceNotePath()`
- ✅ Used in `Message` model with `LegacyMessageCodec.voice`

### Playback (`chat_screen.dart:3247-3680`)

**Widget**: `_VoiceMessage`
- ✅ Signed URL via `Supa.attachmentUrl(path)`
- ✅ Deterministic pseudo-random waveform (stable, no data storage)
- ✅ Playback state: play/pause, seek, position
- ✅ Speed control: 1.0x → 1.5x → 2.0x (cyclic)
- ✅ Only one voice plays at a time (singleton `_currentlyPlaying`)
- ✅ Error handling: PlatformException caught, user-friendly error shown
- ✅ URL validation: scheme must be http/https
- ✅ Waveform height 6-36px, 40 bars, smooth animation

**UI Features**:
- ✅ Gradient bubble (mine: primary→light, theirs: dark)
- ✅ Duration label (mm:ss)
- ✅ Progress bar with seek
- ✅ Playback rate button with border
- ✅ Visual error display in red accent

---

## 2. Web Implementation — ❌ Missing

### Current State (`web_voice_note.dart`)

```dart
class WebVoiceNoteService {
  static Future<VoiceNoteFailure?> start() async {
    return VoiceNoteFailure.unsupportedPlatform;
  }

  static Future<VoiceNoteOutcome> stopAndUpload(String conversationId) async {
    return VoiceNoteOutcome.failed(VoiceNoteFailure.unsupportedPlatform);
  }

  static Future<void> cancel() async {}

  static Future<({Uint8List bytes, String mime})?> stopToBytes() async {
    return null;
  }
}
```

**Gap**:
- ❌ No MediaRecorder implementation
- ❌ Web users cannot record voice notes
- ❌ Dialog shows "Voice note recording is not available on web yet."

### Needed Implementation for Web:
1. MediaRecorder API to capture Microphone → Blob → ArrayBuffer → Uint8List
2. WebRTC permissions flow (user gesture required for recording start)
3. Encoding to `audio/webm` or `audio/ogg` (browsers differ)
4. Upload via `Supa.uploadAttachment()`
5. Content stored as `voice:{<path>}` format

---

## 3. Database / Supabase — ✅ Complete

### Storage Bucket
- **Bucket**: `chat-files` (private)
- **Size Limit**: 20MB (client-side enforced)
- **MIME Types**: `audio/m4a`
- **Path Pattern**: `<conversation_id>/<sender_id>/<uuid>-<name>`
- **RLS Policy**: Conversation participants only

### Message Model
- **Content Format**: `LegacyMessageCodec.voice` (enum value)
- **Storage**: `messages.content` JSON-encoded path
- **Visibility**: RLS on `messages` ensures participants only

### Attachment Retrieval
```dart
// In supabase.dart
static Future<String> attachmentUrl(String objectPath) async {
  if (bucket == null || bucket!.public) {
    return bucket!.getPublicUrl(objectPath);
  }
  final signed = await bucket!.createSignedUrl(objectPath, 60);
  return signed;
}
```

---

## 4. UI Components — ✅ Complete

### Voice Note Button (`_Composer` in `chat_screen.dart:5034-5069`)

Shows when text is empty:
```dart
PressScale(
  key: const ValueKey('mic-btn'),
  scaleFactor: 0.88,
  onTap: widget.onVoice,
  child: Container(
    // Mic icon, primary color, 36x36
  ),
)
```

### Voice Note Dialog (`_VoiceNoteDialog`, lines 3969-4158)

**Features**:
- ✅ Fullscreen dialog with surface background
- ✅ Recording timer: "Recording 0/60 s"
- ✅ Tap to stop: "Tap to start recording, tap again to stop"
- ✅ Error display in red
- ✅ Visual affordance: red background when recording, dark when sending
- ✅ Microphone icon when idle
- ✅ Level meter animation (5 bars, simulated sine wave)
- ✅ 60-second hard limit
- ✅ Cancel on dispose clears timer
- ✅ `unawaited(VoiceNoteService.cancel())` on recorder active

### Message Actions
Voice notes support:
- ✅ Long-press: message actions (copy, forward, reactions, reply)
- ✅ Reactions: tap emoji under bubble
- ✅ Forward: via conversation picker
- ✅ Reply: inline preview

---

## 5. Integration Points — ✅ Complete

| Endpoint | Status | Notes |
|----------|--------|-------|
| `messages.insert` | ✅ | Via `sendMessage` RPC with optimistic outbox |
| `messages.watch` | ✅ | Realtime subscription includes `contentFormat: 'voice_v1'` |
| `storage` | ✅ | Signed URLs for private `chat-files` bucket |
| `Realtime` | ✅ | `message_reads`, `message_reactions` also stream |

---

## 6. Error Handling

| Error | Message | User Action |
|-------|---------|-------------|
| `permissionDenied` | "Microphone permission is needed for voice notes." | Open app settings |
| `recorderUnavailable` | "The microphone could not be started on this device." | Retry or use text |
| `tooLarge` | "That voice note is too large. Try a shorter recording." | Record shorter |
| `tooLong` | "Voice notes are limited to 60 seconds." | Auto-stops at 60s |
| `uploadFailed` | "Could not send that voice note. Check your connection and try again." | Retry |
| `sessionChanged` | "Your session changed while recording. Try again." | Re-authenticate |
| `unsupportedPlatform` | "Voice note recording is not available on web yet." | **Web has no workaround** |

---

## 7. Test Coverage

| Test Type | Coverage |
|-----------|----------|
| Size validation | ✅ `isVoiceNoteTooLarge(20MB + 1)` |
| Duration validation | ✅ `isVoiceNoteTooLong(60s)` |
| Encode/decode round-trip | ✅ `encodeVoiceNoteContent(path) → decodeVoiceNotePath(content)` |
| Failure messages | ✅ Enum mapping to user strings |
| Permission flow | ✅ Integration test in `voice_note_test.dart` |

---

## 8. Recommendations

### ✅ Keep (No Changes Needed)
1. **All native functionality** — production-ready
2. **Message format** — clean JSON encoding
3. **Playback experience** — excellent UX with waveform, seek, speed
4. **Storage security** — RLS on path
5. **Error messages** — user-friendly

### 🟡 Improve
1. **Audio format for web**: Consider `audio/webm` with VP8 codec (Chrome/Firefox) or `audio/ogg` (Safari)
2. **Compression**: Add client-side compression (Opus at 24kHz mono) to reduce size
3. **Transcription**: Future feature for accessibility (`speech_to_text` package)
4. **Voice memo**: `stopToBytes()` export method is unused — could enable status audio

### 🔴 Critical
**Web voice notes are completely non-functional.** The feature should either:
- Be hidden for web users (remove mic button from composer)
- Or implement full MediaRecorder stack

---

## 9. Summary Table

| Component | Status | Line Reference |
|-----------|--------|----------------|
| `VoiceNoteService.start()` | ✅ Native works | `voice_note.dart:23-36` |
| `VoiceNoteService.stopAndUpload()` | ✅ Native works | `voice_note.dart:41-85` |
| `VoiceNoteService.cancel()` | ✅ Native works | `voice_note.dart:88-93` |
| `WebVoiceNoteService` | ❌ Stubbed | `web_voice_note.dart:1-31` |
| `_VoiceMessage` widget | ✅ Complete | `chat_screen.dart:3247-3680` |
| `_VoiceNoteDialog` | ✅ Complete | `chat_screen.dart:3969-4159` |
| `encodeVoiceNoteContent` | ✅ Complete | `voice_note_codec.dart:20-21` |
| `decodeVoiceNotePath` | ✅ Complete | `voice_note_codec.dart:23-33` |
| `audio/m4a` storage | ✅ Complete | `voice_note.dart:68` |
| 20MB limit | ✅ Complete | `voice_note_codec.dart:6` |
| 60s limit | ✅ Complete | `voice_note_codec.dart:7` |
| `Realtime` sync | ✅ Complete | Via `watchMessages()` |
| `Outbox` integration | ✅ Complete | `voice_note_send.dart:28-49` |

---

## Verdict

**Native voice notes are fully functional with excellent UX.**
**Web voice notes are completely missing and must be implemented or hidden.**

| Priority | Action |
|----------|--------|
| 🔴 **P0** | Implement Web Voice Notes OR hide mic button on web |
| 🟡 **P1** | Add audio compression for smaller files |
| 🟡 **P1** | Add status audio (unused `stopToBytes`) |
| 🟢 **P2** | Voice transcription for accessibility |

---

*Report generated by autonomous analysis. No code changes made.*