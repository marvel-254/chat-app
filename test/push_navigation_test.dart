import 'package:bro_chat/services/push/push_message_target.dart';
import 'package:bro_chat/services/push/push_navigation.dart';
import 'package:flutter_test/flutter_test.dart';

const conversation = 'aabbccdd-1234-1234-1234-001122334455';
const recipient = '11223344-1234-1234-1234-556677889900';
const callId = 'aabbccdd-1234-1234-1234-667788990011';

void main() {
  group('resolveLocation', () {
    PushMessageTarget target({
      String kind = 'message',
      String? call,
      String? conv,
    }) =>
        PushMessageTarget(
          conv ?? conversation,
          recipient,
          kind: kind,
          callId: call,
        );

    test('plain message routes to the chat screen when not already there', () {
      expect(
        resolveLocation(target(), Uri.parse('https://bro.app/conversations')),
        '/chat/$conversation',
      );
    });

    test('plain message is skipped when already on that chat', () {
      expect(
        resolveLocation(target(), Uri.parse('https://bro.app/chat/$conversation')),
        isNull,
      );
    });

    test('missed call routes to recent calls with the call id', () {
      expect(
        resolveLocation(
          target(kind: 'missed_call', call: callId),
          Uri.parse('https://bro.app/conversations'),
        ),
        '/recent-calls?id=$callId',
      );
    });

    test('missed call is skipped when already on that recent call row', () {
      expect(
        resolveLocation(
          target(kind: 'missed_call', call: callId),
          Uri.parse('https://bro.app/recent-calls?id=$callId'),
        ),
        isNull,
      );
    });

    test('missed call without a call id does not navigate', () {
      expect(
        resolveLocation(
          target(kind: 'missed_call'),
          Uri.parse('https://bro.app/conversations'),
        ),
        isNull,
      );
    });

    test('incoming call returns null so the caller pushes a resolved call', () {
      // The record/profile resolution happens in PushNavigation._handlePush;
      // resolveLocation signals "push the call screen" by returning null.
      expect(
        resolveLocation(
          target(kind: 'incoming_call', call: callId),
          Uri.parse('https://bro.app/conversations'),
        ),
        isNull,
      );
    });

    test('incoming call without a call id falls back to recent calls', () {
      expect(
        resolveLocation(
          target(kind: 'incoming_call'),
          Uri.parse('https://bro.app/conversations'),
        ),
        '/recent-calls',
      );
    });
  });
}
