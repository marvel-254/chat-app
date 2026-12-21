import 'package:bro_chat/models/profile.dart';
import 'package:bro_chat/services/chat_list_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Conversation _conversation(Map<String, dynamic> extra) =>
    Conversation.fromJson({
      'id': 'conv-1',
      'created_at': '2026-01-01T00:00:00.000Z',
      'updated_at': '2026-01-01T00:00:00.000Z',
      ...extra,
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Conversation archive flag', () {
    test('defaults to false when the RPC does not return the column', () {
      expect(_conversation({}).isArchived, isFalse);
    });

    test('parses is_archived from the list RPC', () {
      expect(_conversation({'is_archived': true}).isArchived, isTrue);
      expect(_conversation({'is_archived': false}).isArchived, isFalse);
    });

    test('round-trips through the local cache JSON', () {
      final conv = _conversation({'is_archived': true});
      expect(Conversation.fromJson(conv.toJson()).isArchived, isTrue);
    });
  });

  group('ChatListState marked-unread override', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('mark, load and unmark are scoped to an account', () async {
      await ChatListState.setMarkedUnread('alice', 'conv-1', true);
      await ChatListState.setMarkedUnread('alice', 'conv-2', true);
      await ChatListState.setMarkedUnread('bob', 'conv-3', true);

      expect(
          await ChatListState.loadMarkedUnread('alice'), {'conv-1', 'conv-2'});
      expect(await ChatListState.loadMarkedUnread('bob'), {'conv-3'});

      await ChatListState.setMarkedUnread('alice', 'conv-1', false);
      expect(await ChatListState.loadMarkedUnread('alice'), {'conv-2'});
    });
  });
}
