import 'package:bro_chat/models/profile.dart';
import 'package:flutter_test/flutter_test.dart';

Conversation conversation({
  String? status,
  String? direction,
  bool group = false,
}) =>
    Conversation(
      id: 'conversation-1',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 2),
      peerId: group ? null : 'peer-1',
      isGroup: group,
      requestStatus: status,
      requestDirection: direction,
    );

void main() {
  group('persistent message request state', () {
    test('legacy cached JSON remains readable and round-trips', () {
      final legacy = <String, dynamic>{
        'id': 'conversation-1',
        'created_at': '2026-01-01T00:00:00.000Z',
        'updated_at': '2026-01-02T00:00:00.000Z',
        'peer_id': 'peer-1',
        'peer_username': 'peer',
        'peer_display_name': 'Peer',
        'last_message': 'hello',
        'unread_count': 2,
        'is_archived': true,
      };

      final parsed = Conversation.fromJson(legacy);
      expect(parsed.requestStatus, isNull);
      expect(parsed.requestDirection, isNull);
      expect(parsed.canParticipateInMessages, isTrue);
      expect(parsed.canStartCall, isTrue);
      expect(parsed.isArchived, isTrue);
      expect(parsed.unreadCount, 2);

      final cached = parsed.toJson();
      expect(cached['peer_username'], 'peer');
      expect(cached['last_message'], 'hello');
      expect(cached['is_archived'], isTrue);
      expect(Conversation.fromJson(cached).id, parsed.id);
    });

    test('incoming pending request requires acceptance', () {
      final request = conversation(status: 'pending', direction: 'incoming');
      expect(request.isIncomingMessageRequest, isTrue);
      expect(request.isHiddenMessageRequest, isFalse);
      expect(request.canParticipateInMessages, isFalse);
      expect(request.canStartCall, isFalse);
    });

    test('outgoing pending request can send only the first message', () {
      final request = conversation(status: 'pending', direction: 'outgoing');
      expect(request.isOutgoingMessageRequest, isTrue);
      expect(request.isHiddenMessageRequest, isFalse);
      expect(request.canParticipateInMessages, isTrue);
      expect(request.canStartCall, isFalse);
    });

    test('accepted and declined states preserve their distinct behavior', () {
      final accepted = conversation(status: 'accepted', direction: 'incoming');
      expect(accepted.canParticipateInMessages, isTrue);
      expect(accepted.canStartCall, isTrue);

      final incomingDeclined =
          conversation(status: 'declined', direction: 'incoming');
      expect(incomingDeclined.isHiddenMessageRequest, isTrue);
      expect(incomingDeclined.canParticipateInMessages, isFalse);
      expect(incomingDeclined.canStartCall, isFalse);

      final outgoingDeclined =
          conversation(status: 'declined', direction: 'outgoing');
      expect(outgoingDeclined.isHiddenMessageRequest, isFalse);
      expect(outgoingDeclined.canParticipateInMessages, isFalse);
    });

    test('groups retain messaging but not direct-call capability', () {
      final group = conversation(group: true);
      expect(group.canParticipateInMessages, isTrue);
      expect(group.canStartCall, isFalse);
      expect(group.isHiddenMessageRequest, isFalse);
    });
  });
}
