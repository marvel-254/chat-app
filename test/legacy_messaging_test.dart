import 'package:bro_chat/services/messaging/legacy_message_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
      'legacy decoding preserves ambiguous old content and never decodes new plaintext',
      () {
    const fixture = 'AAAAAAAAAAAAAAAAr5MQ2ZHssejaqAlJSant6IASzuj0oNM4NSH+qg==';
    final correct = LegacyMessageCodec.historicalKey('bob', 'alice');
    final wrong = LegacyMessageCodec.historicalKey('bob', 'carol');
    expect(
        LegacyMessageCodec.display(
            fixture, LegacyMessageCodec.unversioned, correct),
        'legacy hello');
    expect(
        LegacyMessageCodec.display(
            fixture, LegacyMessageCodec.unversioned, wrong),
        fixture);
    expect(
        LegacyMessageCodec.display(
            fixture, LegacyMessageCodec.plaintext, correct),
        fixture);
    expect(
        LegacyMessageCodec.display(
            'not valid ciphertext', LegacyMessageCodec.unversioned, correct),
        'not valid ciphertext');
    expect(LegacyMessageCodec.display('not exposed', 'unknown', correct),
        'Unsupported message format');
  });
}
