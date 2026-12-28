import 'package:bro_chat/services/message_preview.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pinned previews use readable structured-message labels', () {
    expect(
      messagePreviewText('voice:{"path":"chat/a.m4a"}', format: 'legacy_unversioned'),
      'Voice note',
    );
    expect(
      messagePreviewText('attachment:{"kind":"image","name":"photo.jpg"}'),
      'Photo',
    );
    expect(
      messagePreviewText('offline_attachment:{"kind":"video","name":"clip.mp4"}'),
      'Video',
    );
    expect(
      messagePreviewText('{"type":"poll","question":"Tea?"}', format: 'poll_v1'),
      'Poll: Tea?',
    );
  });

  test('malformed payloads never leak into previews', () {
    expect(messagePreviewText('voice:{bad'), 'Voice note unavailable');
    expect(messagePreviewText('attachment:{bad'), 'Attachment unavailable');
    expect(messagePreviewText('{bad', format: 'poll_v1'), 'Poll unavailable');
    expect(messagePreviewText('', format: 'poll_v1'), 'Poll unavailable');
    expect(messagePreviewText('📊 Poll', format: 'poll_v1'), 'Poll');
    expect(
      messagePreviewText(
        '{"question":"Private original poll"}',
        format: 'poll_v1',
        forwarded: true,
      ),
      'Poll',
    );
    expect(
      messagePreviewText('sig2:secret', format: 'signal_v1'),
      '[Encrypted message from before encryption was disabled]',
    );
  });

  test('plain text remains readable and whitespace is normalized', () {
    expect(messagePreviewText(' hello\n world '), 'hello world');
    expect(messagePreviewText(''), '[Empty message]');
  });
}
