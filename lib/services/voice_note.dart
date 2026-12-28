import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:uuid/uuid.dart';

import 'supabase.dart';
import 'voice_note_codec.dart';
import 'voice_note_send.dart';
import 'web_voice_note.dart';
import 'chat_mime_type.dart';

/// Recording and upload only. Playing a note is the player's job: the private
/// `chat-files` bucket needs a short-lived signed URL, which is resolved at
/// playback time by [Supa.attachmentUrl].
class VoiceNoteService {
  static final AudioRecorder _recorder = AudioRecorder();
  static const Uuid _uuid = Uuid();
  static Future<VoiceNoteFailure?>? _startInFlight;
  static Timer? _recordingTimer;
  static const Duration _maxRecordingDuration = Duration(seconds: 60);

  static String get _tmpPath => 'audioplayerscache/${_uuid.v4()}.m4a';

  /// Returns null when recording started, otherwise the reason it did not.
  static Future<VoiceNoteFailure?> start() {
    final inFlight = _startInFlight;
    if (inFlight != null) return inFlight;
    final pending = kIsWeb
        ? WebVoiceNoteService.start()
        : _startNative();
    _startInFlight = pending;
    return pending.whenComplete(() {
      if (identical(_startInFlight, pending)) _startInFlight = null;
    });
  }

  static Future<VoiceNoteFailure?> _startNative() async {
    try {
      final status = await Permission.microphone.request();
      if (status != PermissionStatus.granted) {
        return VoiceNoteFailure.permissionDenied;
      }
      await _recorder.stop();
      await _recorder.start(const RecordConfig(), path: _tmpPath);
      _startRecordingTimer();
      return null;
    } catch (_) {
      return VoiceNoteFailure.recorderUnavailable;
    }
  }

  static void _startRecordingTimer() {
    _recordingTimer?.cancel();
    _recordingTimer = Timer(_maxRecordingDuration, () async {
      try {
        await _recorder.stop();
      } catch (_) {}
    });
  }

  static void _cancelRecordingTimer() {
    _recordingTimer?.cancel();
    _recordingTimer = null;
  }

  /// Stops and uploads the clip. No message is written here: the caller puts
  /// the encoded content into [MessageOutbox] so it gets the same optimistic
  /// status, retries and identity checks as a text message.
  static Future<VoiceNoteOutcome> stopAndUpload(String conversationId) async {
    if (kIsWeb) return WebVoiceNoteService.stopAndUpload(conversationId);
    _cancelRecordingTimer();
    final path = await _recorder.stop();
    if (path == null) {
      return VoiceNoteOutcome.failed(VoiceNoteFailure.recorderUnavailable);
    }
    try {
      final file = File(path);
      if (!file.existsSync()) {
        return VoiceNoteOutcome.failed(VoiceNoteFailure.uploadFailed);
      }
      final bytes = await file.readAsBytes();
      if (isVoiceNoteTooLarge(bytes.length)) {
        return VoiceNoteOutcome.failed(VoiceNoteFailure.tooLarge);
      }
      final owner = Supa.currentUser?.id;
      if (owner == null) {
        return VoiceNoteOutcome.failed(VoiceNoteFailure.sessionChanged);
      }
      if (Supa.currentUser?.id != owner) {
        return VoiceNoteOutcome.failed(VoiceNoteFailure.sessionChanged);
      }
      final messageId = _uuid.v4();
      final filename = '$messageId.m4a';
      final attachment = await Supa.uploadAttachment(
        conversationId,
        bytes,
        filename,
        chatMimeType(filename),
      );
      if (Supa.currentUser?.id != owner) {
        return VoiceNoteOutcome.failed(VoiceNoteFailure.sessionChanged);
      }
      final objectPath = attachment['path'] as String?;
      if (objectPath == null || objectPath.isEmpty) {
        return VoiceNoteOutcome.failed(VoiceNoteFailure.uploadFailed);
      }
      final uploadedMime = attachment['mime'];
      return VoiceNoteOutcome.success(
        objectPath,
        mime: uploadedMime is String && uploadedMime.isNotEmpty
            ? uploadedMime
            : chatMimeType('$messageId.m4a'),
      );
    } catch (_) {
      return VoiceNoteOutcome.failed(VoiceNoteFailure.uploadFailed);
    } finally {
      try {
        await File(path).delete();
      } catch (_) {}
    }
  }

  /// Abort an in-progress recording when the dialog is dismissed.
  static Future<void> cancel() async {
    if (kIsWeb) return WebVoiceNoteService.cancel();
    _cancelRecordingTimer();
    try {
      await _recorder.stop();
    } catch (_) {}
  }

  /// Stops recording and returns the raw audio bytes + MIME for a
  /// non-chat destination (e.g. status audio). Native returns m4a.
  static Future<({Uint8List bytes, String mime})?> stopToBytes() async {
    if (kIsWeb) return WebVoiceNoteService.stopToBytes();
    _cancelRecordingTimer();
    final path = await _recorder.stop();
    if (path == null) return null;
    try {
      final file = File(path);
      if (!file.existsSync()) return null;
      final bytes = await file.readAsBytes();
      if (isVoiceNoteTooLarge(bytes.length)) return null;
      return (bytes: bytes, mime: chatMimeType(path));
    } catch (_) {
      return null;
    } finally {
      try {
        await File(path).delete();
      } catch (_) {}
    }
  }
}
