import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bro_chat/models/profile.dart';
import 'package:bro_chat/services/encrypted_store.dart';
import 'package:bro_chat/services/local_cache.dart';

Conversation _conversation(String id, String peerId) => Conversation(
      id: id,
      createdAt: DateTime.utc(2026, 12, 26),
      updatedAt: DateTime.utc(2026, 12, 26),
      peerId: peerId,
      peerDisplayName: 'Peer $peerId',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  test('conversation caches remain isolated by account', () async {
    await LocalCache.saveConversations(
      'alice',
      <Conversation>[_conversation('alice-chat', 'alice-peer')],
    );
    await LocalCache.saveConversations(
      'bob',
      <Conversation>[_conversation('bob-chat', 'bob-peer')],
    );

    expect(
      (await LocalCache.loadConversations('alice'))?.single.id,
      'alice-chat',
    );
    expect(
      (await LocalCache.loadConversations('bob'))?.single.id,
      'bob-chat',
    );
    expect(await LocalCache.loadConversations('charlie'), isNull);
  });

  test('message cache preserves read state and reactions', () async {
    final message = Message(
      id: 'message-1',
      conversationId: 'chat',
      senderId: 'sender',
      content: 'hello',
      createdAt: DateTime.utc(2026, 12, 26),
      readByPeer: true,
      forwardFromId: 'original-message',
      reactions: const [
        {'message_id': 'message-1', 'emoji': '👍', 'user_id': 'peer'},
      ],
    );
    await LocalCache.saveMessages('alice', 'chat', [message]);

    final cached = (await LocalCache.loadMessages('alice', 'chat'))?.single;
    expect(cached?.readByPeer, isTrue);
    expect(cached?.forwardFromId, 'original-message');
    expect(cached?.reactions.single['emoji'], '👍');
  });

  test('message cache skips malformed entries without losing valid history',
      () async {
    final valid = Message(
      id: 'message-valid',
      conversationId: 'chat',
      senderId: 'sender',
      content: 'still available',
      contentFormat: 'legacy_plaintext',
      createdAt: DateTime.utc(2026, 12, 26),
    );
    // _messageKey appends ".msg" to a prefix that already ends in ".".
    const key = 'bro.cache.v1..msg.alice.chat';
    final raw = jsonEncode([
      valid.toJson(),
      {'id': 'missing-required-fields'},
      'not an object',
    ]);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      key,
      await EncryptedStore.encryptString(raw, aad: key),
    );
    final cached = await LocalCache.loadMessages('alice', 'chat');
    expect(cached, hasLength(1));
    expect(cached?.single.id, 'message-valid');
    expect(cached?.single.contentFormat, 'legacy_plaintext');
  });

  test('message decoding accepts nullable content format and cached reactions',
      () {
    final message = Message.fromJson({
      'id': 'message-null-format',
      'conversation_id': 'chat',
      'sender_id': 'sender',
      'content': 'hello',
      'content_format': null,
      'created_at': '2026-12-26T00:00:00Z',
      'read_by_peer': true,
      'reactions': [
        {'emoji': '👍', 'user_id': 'peer'},
        'malformed reaction',
      ],
    });

    expect(message.contentFormat, 'legacy_unversioned');
    expect(message.readByPeer, isTrue);
    expect(message.reactions.single['emoji'], '👍');
  });

  test('draft cleanup preserves a newer draft', () async {
    await LocalCache.saveDraft('alice', 'chat', 'sent text');
    await LocalCache.clearDraftIfMatches('alice', 'chat', 'sent text');
    expect(await LocalCache.loadDraft('alice', 'chat'), isEmpty);

    await LocalCache.saveDraft('alice', 'chat', 'newer draft');
    await LocalCache.clearDraftIfMatches('alice', 'chat', 'sent text');
    expect(await LocalCache.loadDraft('alice', 'chat'), 'newer draft');
  });
}
