import 'package:bro_chat/services/supabase.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GIF upload URL validation', () {
    test('accepts HTTPS Giphy media hosts', () {
      expect(
        Supa.isSupportedGifUrl('https://media.giphy.com/media/abc/giphy.gif'),
        isTrue,
      );
      expect(
        Supa.isSupportedGifUrl('https://media3.giphy.com/media/abc/giphy.gif'),
        isTrue,
      );
    });

    test('rejects HTTP, other hosts, and lookalike domains', () {
      expect(Supa.isSupportedGifUrl('http://media.giphy.com/a.gif'), isFalse);
      expect(Supa.isSupportedGifUrl('https://example.com/a.gif'), isFalse);
      expect(
        Supa.isSupportedGifUrl('https://media.giphy.com.evil.test/a.gif'),
        isFalse,
      );
    });

    test('rejects non-Giphy uploads before touching storage', () async {
      await expectLater(
        Supa.uploadAttachmentFromUrl(
          '00000000-0000-4000-8000-000000000000',
          'https://example.com/a.gif',
          'gif',
        ),
        throwsA(isA<Exception>()),
      );
    });
  });
}
