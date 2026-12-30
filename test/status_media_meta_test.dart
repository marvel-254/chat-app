import 'package:bro_chat/services/status_media_meta.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('voice status filenames preserve native M4A and web WebM metadata', () {
    expect(statusVoiceNoteFilename(12, 'audio/m4a'), 'status-12.m4a');
    expect(statusVoiceNoteFilename(12, 'audio/mp4; codecs=mp4a.40.2'),
        'status-12.m4a');
    expect(statusVoiceNoteFilename(12, 'audio/webm;codecs=opus'),
        'status-12.webm');
  });

  test('status media kind accepts discriminators and legacy MIME values', () {
    expect(statusMediaKind(null), 'image');
    expect(statusMediaKind('image'), 'image');
    expect(statusMediaKind('video'), 'video');
    expect(statusMediaKind('video/mp4'), 'video');
    expect(statusMediaKind('audio/webm;codecs=opus'), 'audio');
  });

  group('StatusMediaPlan.forFilename', () {
    test('photos map to image MIME types with a 5 MB cap', () {
      for (final name in ['a.png', 'a.webp', 'a.gif', 'a.jpg', 'a.jpeg']) {
        final plan = StatusMediaPlan.forFilename(name);
        expect(plan.kind, 'image', reason: name);
        expect(plan.maxBytes, StatusMediaPlan.photoMaxBytes, reason: name);
      }
      expect(StatusMediaPlan.forFilename('a.png').contentType, 'image/png');
      expect(StatusMediaPlan.forFilename('a.webp').contentType, 'image/webp');
      expect(StatusMediaPlan.forFilename('a.gif').contentType, 'image/gif');
      expect(StatusMediaPlan.forFilename('a.jpg').contentType, 'image/jpeg');
    });

    test('videos map to video MIME types with a 20 MB cap', () {
      final mp4 = StatusMediaPlan.forFilename('clip.mp4');
      expect(mp4.kind, 'video');
      expect(mp4.contentType, 'video/mp4');
      expect(mp4.maxBytes, StatusMediaPlan.videoMaxBytes);

      expect(StatusMediaPlan.forFilename('clip.mov').contentType,
          'video/quicktime');
      expect(StatusMediaPlan.forFilename('clip.m4v').contentType, 'video/mp4');
      expect(StatusMediaPlan.forFilename('clip.mkv').contentType,
          'video/x-matroska');
    });

    test('a .webm file is treated as video, not audio, by filename', () {
      final plan = StatusMediaPlan.forFilename('clip.webm');
      expect(plan.kind, 'video');
      expect(plan.contentType, 'video/webm');
      expect(plan.maxBytes, StatusMediaPlan.videoMaxBytes);
    });

    test('voice notes can explicitly disambiguate WebM audio', () {
      final plan = StatusMediaPlan.forFilename('status-12.webm', kind: 'audio');
      expect(plan.kind, 'audio');
      expect(plan.contentType, 'audio/webm');
      expect(plan.extension, '.webm');
      expect(plan.maxBytes, StatusMediaPlan.audioMaxBytes);
    });

    test('voice-note extensions map to audio MIME types with a 5 MB cap', () {
      expect(StatusMediaPlan.forFilename('note.m4a').contentType, 'audio/mp4');
      expect(StatusMediaPlan.forFilename('note.m4a').kind, 'audio');
      expect(StatusMediaPlan.forFilename('note.m4a').maxBytes,
          StatusMediaPlan.audioMaxBytes);
      expect(StatusMediaPlan.forFilename('note.aac').contentType, 'audio/aac');
      expect(StatusMediaPlan.forFilename('note.wav').contentType, 'audio/wav');
      expect(StatusMediaPlan.forFilename('note.ogg').contentType, 'audio/ogg');
      expect(StatusMediaPlan.forFilename('note.opus').contentType, 'audio/opus');
    });

    test('unknown extensions fall back to a JPEG photo without changing cap', () {
      final plan = StatusMediaPlan.forFilename('mystery.xyz');
      expect(plan.kind, 'image');
      expect(plan.contentType, 'image/jpeg');
      expect(plan.extension, '.jpg');
      expect(plan.maxBytes, StatusMediaPlan.photoMaxBytes);
    });

    test('extension matching is case-insensitive and ignores a missing dot', () {
      expect(StatusMediaPlan.forFilename('CLIP.MP4').contentType, 'video/mp4');
      expect(StatusMediaPlan.forFilename('noext').kind, 'image');
      expect(StatusMediaPlan.forFilename('trailing.').kind, 'image');
    });

    test('forMime disambiguates WebM audio from WebM video', () {
      expect(StatusMediaPlan.forMime('audio/webm').kind, 'audio');
      expect(StatusMediaPlan.forMime('audio/webm').contentType, 'audio/webm');
      expect(StatusMediaPlan.forMime('audio/webm').maxBytes,
          StatusMediaPlan.audioMaxBytes);

      expect(StatusMediaPlan.forMime('video/webm').kind, 'video');
      expect(StatusMediaPlan.forMime('video/webm').contentType, 'video/webm');
      expect(StatusMediaPlan.forMime('video/webm').maxBytes,
          StatusMediaPlan.videoMaxBytes);

      expect(StatusMediaPlan.forMime('video/mp4').kind, 'video');
      expect(StatusMediaPlan.forMime('video/mp4').contentType, 'video/mp4');

      final nativeAudio = StatusMediaPlan.forMime('audio/mp4; codecs=mp4a');
      expect(nativeAudio.kind, 'audio');
      expect(nativeAudio.contentType, 'audio/mp4');
      expect(nativeAudio.extension, '.m4a');
      expect(nativeAudio.maxBytes, StatusMediaPlan.audioMaxBytes);
      expect(StatusMediaPlan.forMime('audio/m4a').contentType, 'audio/mp4');
      expect(StatusMediaPlan.forMime('video/quicktime').extension, '.mov');
      expect(StatusMediaPlan.forMime('image/heic').kind, 'image');
    });

    test('every emitted content type matches its bucket whitelist', () {
      const allowed = <String>{
        'image/jpeg', 'image/png', 'image/webp', 'image/gif',
        'image/heic', 'image/heif',
        'video/mp4', 'video/webm', 'video/quicktime', 'video/x-matroska',
        'audio/webm', 'audio/mp4', 'audio/aac', 'audio/wav', 'audio/ogg',
        'audio/opus',
      };
      for (final name in [
        'a.jpg', 'a.jpeg', 'a.png', 'a.webp', 'a.gif', 'a.heic', 'a.heif',
        'a.mp4', 'a.m4v', 'a.mov', 'a.mkv', 'a.webm', 'a.m4a', 'a.aac',
        'a.wav', 'a.ogg', 'a.opus',
      ]) {
        final plan = StatusMediaPlan.forFilename(name);
        expect(allowed, contains(plan.contentType), reason: name);
        expect(plan.extension.startsWith('.'), isTrue, reason: name);
      }
    });
  });

  group('status media size limits', () {
    test('video cap is 20 MB and larger is rejected by the caller', () {
      expect(StatusMediaPlan.videoMaxBytes, 20 * 1024 * 1024);
      expect(StatusMediaPlan.photoMaxBytes, 5 * 1024 * 1024);
      expect(StatusMediaPlan.audioMaxBytes, 5 * 1024 * 1024);
    });
  });
}