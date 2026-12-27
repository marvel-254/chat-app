import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../models/pending_message.dart';
import 'offline_blob_store.dart';
import 'local_cache.dart';
import 'supabase.dart';

typedef AttachmentUploader = Future<Map<String, dynamic>> Function(
  String conversationId,
  Uint8List bytes,
  String name,
  String mimeType,
);

typedef OfflineMessageSender = Future<void> Function(
  String conversationId,
  String content, {
  Duration? expiry,
  String? replyToId,
  String? expectedSenderId,
  String? messageId,
});

typedef AttachmentDeleter = Future<void> Function(String path);
typedef OfflineBlobReader = Future<Uint8List?> Function(String id);

/// Delivers both plain text and staged attachment outbox entries.
///
/// The callbacks are injectable so attachment retry behavior can be tested
/// without a cloud backend. The default implementation uses Supabase and the
/// same encrypted blob store used by the composer.
class OfflineMessageDelivery {
  OfflineMessageDelivery({
    AttachmentUploader? uploadAttachment,
    OfflineMessageSender? sendMessage,
    AttachmentDeleter? deleteAttachment,
    OfflineBlobReader? readBlob,
    bool Function(String senderId)? isSenderActive,
    Future<void> Function(PendingMessage item)? onDelivered,
  })  : uploadAttachment = uploadAttachment ?? Supa.uploadAttachment,
        sendMessage = sendMessage ?? _sendWithSupabase,
        deleteAttachment = deleteAttachment ?? Supa.deleteAttachment,
        readBlob = readBlob ?? OfflineBlobStore.read,
        isSenderActive = isSenderActive ??
            ((senderId) => Supa.currentUser?.id == senderId),
        onDelivered = onDelivered;

  final AttachmentUploader uploadAttachment;
  final OfflineMessageSender sendMessage;
  final AttachmentDeleter deleteAttachment;
  final OfflineBlobReader readBlob;
  final bool Function(String senderId) isSenderActive;
  final Future<void> Function(PendingMessage item)? onDelivered;

  static const _offlinePrefix = 'offline_attachment:';

  static Future<void> _sendWithSupabase(
    String conversationId,
    String content, {
    Duration? expiry,
    String? replyToId,
    String? expectedSenderId,
    String? messageId,
  }) async {
    await Supa.sendMessage(
      conversationId,
      content,
      expiry: expiry,
      replyToId: replyToId,
      expectedSenderId: expectedSenderId,
      messageId: messageId,
    );
  }

  void _ensureActive(String senderId) {
    if (!isSenderActive(senderId)) {
      throw StateError('The sender is no longer signed in.');
    }
  }

  Future<void> _afterDelivered(PendingMessage item) async {
    // Draft cleanup is best effort and must never turn a successful send into
    // a retry (which could duplicate a message).
    try {
      if (!isSenderActive(item.senderId)) return;
      if (!item.content.startsWith(_offlinePrefix)) {
        // Do not let a newer draft be overwritten by a delayed send completion.
        await LocalCache.clearDraftIfMatches(
          item.senderId,
          item.conversationId,
          item.content,
        );
      }
      await onDelivered?.call(item);
    } catch (_) {}
  }

  /// Sends one persisted outbox item. The stable local id is reused as the
  /// server message id, making a retry safe when the first response was lost.
  Future<void> deliver(PendingMessage item) async {
    _ensureActive(item.senderId);
    if (!item.content.startsWith(_offlinePrefix)) {
      final now = DateTime.now();
      final expiry = item.expiresAt != null && item.expiresAt!.isAfter(now)
          ? item.expiresAt!.difference(now)
          : null;
      await sendMessage(
        item.conversationId,
        item.content,
        expiry: expiry,
        replyToId: item.replyToId,
        expectedSenderId: item.senderId,
        messageId: item.localId,
      );
      await _afterDelivered(item);
      return;
    }

    final bytes = await readBlob(item.localId);
    if (bytes == null) {
      throw StateError('The saved attachment is no longer available.');
    }
    _ensureActive(item.senderId);
    final decoded = jsonDecode(
      item.content.substring(_offlinePrefix.length),
    ) as Map<String, dynamic>;
    final name = decoded['name'] as String? ?? 'attachment';
    final mime =
        decoded['mime_type'] as String? ?? 'application/octet-stream';
    final uploaded = await uploadAttachment(
      item.conversationId,
      bytes,
      name,
      mime,
    );
    try {
      _ensureActive(item.senderId);
      final now = DateTime.now();
      final expiry = item.expiresAt != null && item.expiresAt!.isAfter(now)
          ? item.expiresAt!.difference(now)
          : null;
      await sendMessage(
        item.conversationId,
        'attachment:${jsonEncode(uploaded)}',
        expiry: expiry,
        replyToId: item.replyToId,
        expectedSenderId: item.senderId,
        messageId: item.localId,
      );
      await _afterDelivered(item);
    } catch (_) {
      // Do not leave an uploaded object behind when the message insert failed.
      // Cleanup is best effort and must not hide the original send failure.
      final objectPath = uploaded['path'];
      if (objectPath is String) {
        try {
          await deleteAttachment(objectPath);
        } catch (_) {}
      }
      rethrow;
    }
  }
}
