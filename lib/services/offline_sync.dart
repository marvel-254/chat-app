import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/pending_message.dart';
import 'message_outbox.dart';

/// Coordinates durable outbox delivery for the signed-in account.
///
/// Unlike a chat-screen retry, this coordinator remains active when no chat is
/// open. It listens for connectivity and account changes, flushes only the
/// current account's entries, and asks the app to refresh cloud-backed views
/// after a synchronization pass.
class OfflineSyncCoordinator {
  OfflineSyncCoordinator({
    required this.currentAccountId,
    required this.online,
    required this.send,
    this.accountChanges,
    this.onSynchronized,
  });

  final String? Function() currentAccountId;
  final ValueNotifier<bool> online;
  final Future<void> Function(PendingMessage item) send;
  final Stream<String?>? accountChanges;
  final Future<void> Function()? onSynchronized;

  StreamSubscription<String?>? _accountSubscription;
  Future<void>? _syncFuture;
  bool _syncAgain = false;
  bool _started = false;
  bool _disposed = false;

  late final VoidCallback _onlineListener = _handleOnlineChanged;

  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    online.addListener(_onlineListener);
    _accountSubscription = accountChanges?.listen(
      (_) => unawaited(synchronize()),
    );
    await synchronize();
  }

  void _handleOnlineChanged() {
    if (online.value) unawaited(synchronize());
  }

  /// Runs a synchronization pass, coalescing calls made while one is active.
  /// A call made during a pass schedules another pass, which matters when an
  /// account changes while the previous account's queue is being flushed.
  Future<void> synchronize() {
    if (_disposed) return Future<void>.value();
    if (_syncFuture != null) {
      _syncAgain = true;
      return _syncFuture!;
    }
    final run = _runSyncSafely();
    _syncFuture = run;
    return run.whenComplete(() {
      if (identical(_syncFuture, run)) _syncFuture = null;
      if (_syncAgain && !_disposed) {
        _syncAgain = false;
        unawaited(synchronize());
      }
    });
  }

  Future<void> _runSyncSafely() async {
    try {
      await _runSync();
    } catch (_) {
      // A background reconnect must not become an unhandled async error. The
      // outbox remains durable and the next connectivity/account event retries.
    }
  }

  Future<void> _runSync() async {
    final senderId = currentAccountId();
    if (_disposed || senderId == null || !online.value) return;
    final String accountId = senderId;
    await MessageOutbox.load();
    if (_disposed || !online.value || currentAccountId() != accountId) return;

    await MessageOutbox.flush(
      (item) async {
        if (_disposed || !online.value || currentAccountId() != accountId) {
          throw StateError(
              'Offline, disposed, or account changed before delivery.');
        }
        await send(item);
      },
      senderId: accountId,
      isSenderActive: () =>
          !_disposed && online.value && currentAccountId() == accountId,
    );

    // Never refresh or notify a different account after an in-flight flush.
    if (!_disposed && online.value && currentAccountId() == accountId) {
      await onSynchronized?.call();
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _syncAgain = false;
    online.removeListener(_onlineListener);
    await _accountSubscription?.cancel();
    _accountSubscription = null;
  }
}
