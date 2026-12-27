import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bro_chat/models/profile.dart';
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

  test('draft cleanup preserves a newer draft', () async {
    await LocalCache.saveDraft('alice', 'chat', 'sent text');
    await LocalCache.clearDraftIfMatches('alice', 'chat', 'sent text');
    expect(await LocalCache.loadDraft('alice', 'chat'), isEmpty);

    await LocalCache.saveDraft('alice', 'chat', 'newer draft');
    await LocalCache.clearDraftIfMatches('alice', 'chat', 'sent text');
    expect(await LocalCache.loadDraft('alice', 'chat'), 'newer draft');
  });
}
