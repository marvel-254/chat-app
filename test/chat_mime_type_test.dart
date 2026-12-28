import 'package:bro_chat/services/chat_mime_type.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('chat attachment limit matches the private storage bucket', () {
    expect(chatAttachmentTooLarge(maxChatAttachmentBytes), isFalse);
    expect(chatAttachmentTooLarge(maxChatAttachmentBytes + 1), isTrue);
  });

  group('chatMimeType', () {
    test('maps photos to standard image types', () {
      expect(chatMimeType('a.jpg'), 'image/jpeg');
      expect(chatMimeType('a.jpeg'), 'image/jpeg');
      expect(chatMimeType('a.png'), 'image/png');
      expect(chatMimeType('a.gif'), 'image/gif');
      expect(chatMimeType('a.webp'), 'image/webp');
      expect(chatMimeType('a.heic'), 'image/heic');
    });

    test('maps video containers to their standard types', () {
      expect(chatMimeType('clip.mp4'), 'video/mp4');
      expect(chatMimeType('clip.m4v'), 'video/mp4');
      expect(chatMimeType('clip.mov'), 'video/quicktime');
      expect(chatMimeType('clip.webm'), 'video/webm');
      expect(chatMimeType('clip.mkv'), 'video/x-matroska');
    });

    test('maps voice-note/audio extensions to audio types', () {
      expect(chatMimeType('note.m4a'), 'audio/mp4');
      expect(chatMimeType('note.aac'), 'audio/aac');
      expect(chatMimeType('note.wav'), 'audio/wav');
      expect(chatMimeType('note.ogg'), 'audio/ogg');
      expect(chatMimeType('note.opus'), 'audio/opus');
      expect(chatMimeType('note.mp3'), 'audio/mpeg');
    });

    test('maps documents to standard types', () {
      expect(chatMimeType('f.pdf'), 'application/pdf');
      expect(chatMimeType('f.doc'), 'application/msword');
      expect(chatMimeType('f.docx'),
          'application/vnd.openxmlformats-officedocument.wordprocessingml.document');
      expect(chatMimeType('f.txt'), 'text/plain');
      expect(chatMimeType('f.zip'), 'application/zip');
    });

    test('is case-insensitive and falls back for unknown extensions', () {
      expect(chatMimeType('CLIP.MP4'), 'video/mp4');
      expect(chatMimeType('mystery.xyz'), 'application/octet-stream');
      expect(chatMimeType('noext'), 'application/octet-stream');
      expect(chatMimeType('trailing.'), 'application/octet-stream');
    });

    test('never returns a non-standard video/mov or audio/octet-stream', () {
      // Regression: mov used to map to video/mov and audio to octet-stream.
      expect(chatMimeType('a.mov'), isNot('video/mov'));
      expect(chatMimeType('note.m4a'), isNot('application/octet-stream'));
      expect(chatMimeType('note.wav'), isNot('application/octet-stream'));
    });
  });
}