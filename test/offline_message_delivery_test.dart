import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bro_chat/models/pending_message.dart';
import 'package:bro_chat/services/message_outbox.dart';
import 'package:bro_chat/services/offline_message_delivery.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await MessageOutbox.load();
  });

  test('a failed attachment send stays queued and retries the same item',
      () async {
    const sender = 'attachment-retry-sender';
    final item = PendingMessage(
      localId: 'attachment-retry-message',
      conversationId: 'attachment-retry-conversation',
      senderId: sender,
      content: 'offline_attachment:${jsonEncode({
        'name': 'photo.jpg',
        'mime_type': 'image/jpeg',
        'kind': 'image',
        'size': 3,
      })}',
      createdAt: DateTime.utc(2026, 12, 26, 12),
      status: 'queued',
    );
    await MessageOutbox.put(item);

    var reads = 0;
    var uploads = 0;
    var sends = 0;
    final deletedPaths = <String>[];
    final sentMessageIds = <String?>[];
    final delivery = OfflineMessageDelivery(
      readBlob: (id) async {
        expect(id, item.localId);
        reads++;
        return Uint8List.fromList(<int>[1, 2, 3]);
      },
      uploadAttachment: (conversationId, bytes, name, mimeType) async {
        expect(conversationId, item.conversationId);
        expect(bytes, Uint8List.fromList(<int>[1, 2, 3]));
        expect(name, 'photo.jpg');
        expect(mimeType, 'image/jpeg');
        uploads++;
        return <String, dynamic>{
          'path': 'attachment-upload-$uploads',
          'name': name,
        };
      },
      sendMessage: (
        conversationId,
        content, {
        expiry,
        replyToId,
        expectedSenderId,
        messageId,
      }) async {
        sends++;
        sentMessageIds.add(messageId);
        expect(content, startsWith('attachment:'));
        if (sends == 1) throw StateError('offline');
      },
      deleteAttachment: (path) async {
        deletedPaths.add(path);
      },
      isSenderActive: (_) => true,
    );

    await MessageOutbox.flush(
      delivery.deliver,
      senderId: sender,
      isSenderActive: () => true,
    );

    var remaining = MessageOutbox.forConversation(
      item.conversationId,
      senderId: sender,
    );
    expect(remaining, hasLength(1));
    expect(remaining.single.status, 'failed');
    expect(remaining.single.retryCount, 1);
    expect(deletedPaths, <String>['attachment-upload-1']);

    await MessageOutbox.flush(
      delivery.deliver,
      senderId: sender,
      isSenderActive: () => true,
    );

    remaining = MessageOutbox.forConversation(
      item.conversationId,
      senderId: sender,
    );
    expect(remaining, isEmpty);
    expect(reads, 2);
    expect(uploads, 2);
    expect(sends, 2);
    expect(sentMessageIds, <String?>[item.localId, item.localId]);
  });
}
