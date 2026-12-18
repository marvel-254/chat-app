import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:record/record.dart';
import 'package:uuid/uuid.dart';

import 'supabase.dart';
import 'voice_note_codec.dart';
import 'voice_note_send.dart';

/// Browser recording uses MediaRecorder and its in-memory WebM blob URL.
class WebVoiceNoteService {
  static final AudioRecorder _recorder = AudioRecorder();
  static const Uuid _uuid = Uuid();

  static Timer? _recordingTimer;
  static const Duration _maxRecordingDuration = Duration(seconds: 60);

  static Future<VoiceNoteFailure?> start() => _startWeb();

  static Future<VoiceNoteFailure?> _startWeb() async {
    try {
      if (await _recorder.isRecording()) return null;
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.opus,
          numChannels: 1,
          bitRate: 64000,
        ),
        path: 'bro-voice-note.webm',
      );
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

  static Future<VoiceNoteOutcome> stopAndUpload(String conversationId) async {
    _cancelRecordingTimer();
    final owner = Supa.currentUser?.id;
    if (owner == null) {
      return VoiceNoteOutcome.failed(VoiceNoteFailure.sessionChanged);
    }
    final recording = await stopToBytes();
    if (recording == null) {
      return VoiceNoteOutcome.failed(VoiceNoteFailure.recorderUnavailable);
    }
    if (isVoiceNoteTooLarge(recording.bytes.length)) {
      return VoiceNoteOutcome.failed(VoiceNoteFailure.tooLarge);
    }
    try {
      final messageId = _uuid.v4();
      final attachment = await Supa.uploadAttachment(
        conversationId,
        recording.bytes,
        '$messageId.webm',
        recording.mime,
      );
      if (Supa.currentUser?.id != owner) {
        return VoiceNoteOutcome.failed(VoiceNoteFailure.sessionChanged);
      }
      final objectPath = attachment['path'] as String?;
      if (objectPath == null || objectPath.isEmpty) {
        return VoiceNoteOutcome.failed(VoiceNoteFailure.uploadFailed);
      }
      return VoiceNoteOutcome.success(objectPath, mime: recording.mime);
    } catch (_) {
      return VoiceNoteOutcome.failed(VoiceNoteFailure.uploadFailed);
    }
  }

  static Future<void> cancel() async {
    _cancelRecordingTimer();
    try {
      await _recorder.cancel();
    } catch (_) {}
  }

  static Future<({Uint8List bytes, String mime})?> stopToBytes() async {
    _cancelRecordingTimer();
    try {
      final blobUrl = await _recorder.stop();
      if (blobUrl == null || blobUrl.isEmpty) return null;
      final response = await http.get(Uri.parse(blobUrl));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return null;
      }
      final mime = response.headers['content-type'] ?? 'audio/webm';
      return (bytes: response.bodyBytes, mime: mime);
    } catch (_) {
      return null;
    }
  }
}
