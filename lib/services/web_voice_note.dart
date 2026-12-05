// Web voice-note recording.
//
// dart:js_interop (and the real MediaRecorder implementation) is only usable on
// the web. On native and in tests this file keeps a stubbed class with the same
// shape, so `voice_note.dart` can call it unconditionally without poisoning the
// test compiler. Override the real impl on web via conditional import in
// `_web.dart`/stub split if a full recorder is ever needed; chat voice notes
// are currently recorded with the `record` package on native only.

import 'dart:typed_data';

import 'voice_note_codec.dart';
import 'voice_note_send.dart';

/// Minimal stub for non-web platforms and test environments.
/// Always returns unsupportedPlatform.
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
