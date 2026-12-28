import 'package:bro_chat/services/supabase.dart';
import 'package:bro_chat/services/legacy_message_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('format-aware message display', () {
    test('ordinary plaintext is displayed verbatim', () {
      expect(
        Supa.displayContent(
            'Hello from the sender', LegacyMessageCodec.plaintext),
        'Hello from the sender',
      );
    });

    test('plaintext beginning with Signal prefixes is displayed verbatim', () {
      for (final prefix in ['sig1:', 'sig2:']) {
        final content = '$prefix this is ordinary user text';
        expect(
          Supa.displayContent(content, LegacyMessageCodec.plaintext),
          content,
        );
      }
    });

    test('historical Signal ciphertext is never shown raw', () {
      expect(
        Supa.displayContent(
            'sig2:historical-envelope', LegacyMessageCodec.signal),
        '[Encrypted message from before encryption was disabled]',
      );
    });

    test('unknown or missing formats are not treated as plaintext', () {
      expect(Supa.displayContent('message', 'unsupported'),
          'Unsupported message format');
      expect(
          Supa.displayContent('message', null), 'Unsupported message format');
    });
  });

  test('thread content preserves poll snapshots without changing previews', () {
    const payload = '{"id":"poll-1","question":"Tea?"}';
    expect(
      Supa.messageContentForThread(payload, LegacyMessageCodec.poll),
      payload,
    );
    expect(
      Supa.messageContentForThread(
        payload,
        LegacyMessageCodec.poll,
        forwarded: true,
      ),
      '📊 Poll',
    );
    final previews = Supa.formatConversationPreviews([
      {
        'conversation_id': 'plain',
        'last_message': payload,
        'last_message_format': LegacyMessageCodec.poll,
      },
    ]);
    expect(previews[0]['last_message'], '📊 Poll');
  });

  test('conversation previews use the stored last-message format', () {
    final previews = Supa.formatConversationPreviews([
      {
        'conversation_id': 'plain',
        'last_message': 'sig1: typed by the sender',
        'last_message_format': LegacyMessageCodec.plaintext,
      },
      {
        'conversation_id': 'historic',
        'last_message': 'sig2:historical-envelope',
        'last_message_format': LegacyMessageCodec.signal,
      },
    ]);

    expect(previews[0]['last_message'], 'sig1: typed by the sender');
    expect(previews[1]['last_message'],
        '[Encrypted message from before encryption was disabled]');
  });
}
