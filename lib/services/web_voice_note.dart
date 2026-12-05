import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'supabase.dart';
import 'voice_note_codec.dart';
import 'voice_note_send.dart';

// Web MediaRecorder bindings via dart:js_interop. The recording stays in
// memory (Blob) until upload; we never touch dart:io on web.
@JS()
external dynamic _navigator();

@JS()
class MediaRecorder {
  external factory MediaRecorder(dynamic stream, JSObject options);
  external void start();
  external void stop();
  external void addEventListener(String type, JSFunction? listener);
  external String get mimeType;
}

extension on MediaRecorder {
  Future<Blob> recordToBlob() {
    final completer = Completer<Blob>();
    final collected = <Blob>[];
    addEventListener(
      'dataavailable',
      (event) {
        final data = event.toDart['data'] as Blob;
        if (data.size > 0) collected.add(data);
      }.toJS,
    );
    addEventListener(
      'stop',
      (event) {
        if (collected.isEmpty) {
          completer.completeError(StateError('No audio captured'));
        } else if (collected.length == 1) {
          completer.complete(collected.first);
        } else {
          // Concatenate the collected blobs by creating a new Blob.
          final combined = createBlob(collected);
          completer.complete(combined);
        }
      }.toJS,
    );
    return completer.future;
  }
}

@JS()
external Blob createBlob(List<Blob> parts);

@JS()
class Blob {
  external int get size;
  external String get type;
  external dynamic arrayBuffer();
}

/// Web-only voice note recording using the browser's MediaRecorder API.
///
/// Not used on native (which uses the `record` package via VoiceNoteService).
class WebVoiceNoteService {
  static MediaRecorder? _recorder;
  static final Uuid _uuid = Uuid();

  static bool get supported => kIsWeb &&
      _mediaRecorderAvailable();

  static bool _mediaRecorderAvailable() {
    try {
      final media = _navigator()['mediaDevices'];
      return media != null;
    } catch (_) {
      return true;
    }
  }

  /// Start recording. Returns null on success, or a failure reason.
  static Future<VoiceNoteFailure?> start() async {
    if (!kIsWeb) return VoiceNoteFailure.unsupportedPlatform;
    try {
      final stream = await _getUserMedia();
      final recorder = MediaRecorder(
        stream,
        {'mimeType': 'audio/webm;codecs=opus'}.jsify() as JSObject,
      );
      recorder.start();
      _recorder = recorder;
      return null;
    } catch (_) {
      return VoiceNoteFailure.recorderUnavailable;
    }
  }

  static Future<dynamic> _getUserMedia() async {
    final mediaDevices = _navigator()['mediaDevices'];
    if (mediaDevices == null) throw StateError('mediaDevices unavailable');
    final result = mediaDevices.callMethod(
      'getUserMedia',
      [
        {'audio': true}.jsify(),
        {'video': false}.jsify(),
      ],
    );
    return result is Future ? result : Future.value(result);
  }

  /// Stop recording, get the audio blob, and upload it.
  static Future<VoiceNoteOutcome> stopAndUpload(String conversationId) async {
    if (!kIsWeb) {
      return VoiceNoteOutcome.failed(VoiceNoteFailure.unsupportedPlatform);
    }
    final recorder = _recorder;
    _recorder = null;
    if (recorder == null) {
      return VoiceNoteOutcome.failed(VoiceNoteFailure.recorderUnavailable);
    }
    try {
      final blob = await recorder.recordToBlob();
      if (blob.size == 0) {
        return VoiceNoteOutcome.failed(VoiceNoteFailure.recorderUnavailable);
      }
      if (isVoiceNoteTooLarge(blob.size)) {
        return VoiceNoteOutcome.failed(VoiceNoteFailure.tooLarge);
      }
      final owner = Supa.currentUser?.id;
      if (owner == null) {
        return VoiceNoteOutcome.failed(VoiceNoteFailure.sessionChanged);
      }
      final bytes = Uint8List.view(
        await blob.arrayBuffer() as ByteBuffer,
      );
      final messageId = _uuid.v4();
      final attachment = await Supa.uploadAttachment(
        conversationId,
        bytes,
        '$messageId.webm',
        'audio/webm',
      );
      final objectPath = attachment['path'] as String?;
      if (objectPath == null || objectPath.isEmpty) {
        return VoiceNoteOutcome.failed(VoiceNoteFailure.uploadFailed);
      }
      return VoiceNoteOutcome.success(objectPath);
    } catch (_) {
      return VoiceNoteOutcome.failed(VoiceNoteFailure.uploadFailed);
    }
  }

  static Future<void> cancel() async {
    final recorder = _recorder;
    _recorder = null;
    try {
      recorder?.stop();
    } catch (_) {}
  }
}
