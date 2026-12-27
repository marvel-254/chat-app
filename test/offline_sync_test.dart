import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bro_chat/models/pending_message.dart';
import 'package:bro_chat/services/message_outbox.dart';
import 'package:bro_chat/services/offline_sync.dart';

Future<void> _waitUntil(bool Function() condition) async {
  for (var i = 0; i < 100 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

PendingMessage _item(
  String localId,
  String senderId, {
  int minute = 0,
}) =>
    PendingMessage(
      localId: localId,
      conversationId: 'offline-sync-conversation',
      senderId: senderId,
      content: 'queued $localId',
      createdAt: DateTime.utc(2026, 12, 26, 12, minute),
      status: 'queued',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await MessageOutbox.load();
  });

  test('reconnect flushes durable messages without a chat screen', () async {
    const sender = 'reconnect-sender';
    final item = _item('reconnect-message', sender);
    await MessageOutbox.put(item);
    final online = ValueNotifier<bool>(false);
    final sent = <String>[];
    var synchronized = 0;
    final coordinator = OfflineSyncCoordinator(
      currentAccountId: () => sender,
      online: online,
      send: (value) async {
        sent.add(value.localId);
      },
      onSynchronized: () async {
        synchronized++;
      },
    );

    await coordinator.start();
    expect(sent, isEmpty);

    online.value = true;
    await _waitUntil(() =>
        sent.length == 1 &&
        synchronized > 0 &&
        MessageOutbox.forConversation(
          item.conversationId,
          senderId: sender,
        ).isEmpty);

    expect(sent, <String>['reconnect-message']);
    expect(synchronized, greaterThan(0));
    expect(
      MessageOutbox.forConversation(item.conversationId, senderId: sender),
      isEmpty,
    );
    await coordinator.dispose();
  });

  test('an in-flight account switch does not send the old account queue', () async {
    const alice = 'switching-alice';
    const bob = 'switching-bob';
    for (final item in [
      _item('alice-first', alice, minute: 0),
      _item('alice-second', alice, minute: 1),
      _item('bob-message', bob, minute: 2),
    ]) {
      await MessageOutbox.put(item);
    }

    var account = alice;
    final online = ValueNotifier<bool>(true);
    final accountChanges = StreamController<String?>.broadcast();
    final sent = <String>[];
    final synchronizedFor = <String?>[];
    final coordinator = OfflineSyncCoordinator(
      currentAccountId: () => account,
      online: online,
      accountChanges: accountChanges.stream,
      send: (item) async {
        sent.add(item.localId);
        if (item.localId == 'alice-first') {
          account = bob;
          accountChanges.add(bob);
        }
      },
      onSynchronized: () async {
        synchronizedFor.add(account);
      },
    );

    await coordinator.start();
    await _waitUntil(() =>
        sent.contains('bob-message') &&
        synchronizedFor.contains(bob) &&
        MessageOutbox.forConversation(
          'offline-sync-conversation',
          senderId: bob,
        ).isEmpty);

    expect(sent, contains('alice-first'));
    expect(sent, contains('bob-message'));
    expect(sent, isNot(contains('alice-second')));
    expect(synchronizedFor, <String?>[bob]);
    expect(
      MessageOutbox.forConversation(
        'offline-sync-conversation',
        senderId: alice,
      ).single.localId,
      'alice-second',
    );
    expect(
      MessageOutbox.forConversation(
        'offline-sync-conversation',
        senderId: bob,
      ),
      isEmpty,
    );

    await coordinator.dispose();
    await accountChanges.close();
  });
}
