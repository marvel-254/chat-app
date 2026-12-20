import 'dart:async';

import 'package:bro_chat/models/call_exception.dart';
import 'package:bro_chat/models/call_record.dart';
import 'package:bro_chat/services/call_session_reconcile.dart';
import 'package:flutter_test/flutter_test.dart';

CallRecord record(String id, CallStatus status) => CallRecord({
      'id': id,
      'conversation_id': 'conversation-$id',
      'caller_id': 'caller',
      'callee_id': 'callee',
      'video': false,
      'status': status.name,
      'started_at': '2026-12-20T10:00:00.000Z',
      'expires_at': '2026-12-20T10:02:00.000Z',
      'connected_at': status == CallStatus.connected
          ? '2026-12-20T10:00:10.000Z'
          : null,
      'ended_at': status.terminal ? '2026-12-20T10:00:20.000Z' : null,
    });

void main() {
  setUp(CallSessionReconcile.resetSeams);
  tearDown(CallSessionReconcile.resetSeams);

  test('terminal action applies when the DB accepts it', () async {
    CallSessionReconcile.fakeAdvance =
        (id, action) async => record(id, CallStatus.completed);
    final status = await CallSessionReconcile.applyTerminal(
      callId: 'call-1',
      actorId: 'caller',
      action: 'end',
    );
    expect(status, CallReconcileStatus.applied);
  });

  test('guard raise on a terminal row maps to alreadyTerminal, not throw',
      () async {
    CallSessionReconcile.fakeAdvance = (id, action) async {
      throw const CallException('Call is no longer ringing', code: '42501');
    };
    CallSessionReconcile.fakeGet =
        (id) async => record(id, CallStatus.cancelled);
    final status = await CallSessionReconcile.applyTerminal(
      callId: 'call-2',
      actorId: 'callee',
      action: 'reject',
    );
    expect(status, CallReconcileStatus.alreadyTerminal);
  });

  test('transient failure is retried and eventually applies', () async {
    var attempts = 0;
    CallSessionReconcile.fakeAdvance = (id, action) async {
      attempts++;
      if (attempts < 3) throw TimeoutException('timeout');
      return record(id, CallStatus.completed);
    };
    final status = await CallSessionReconcile.applyTerminal(
      callId: 'call-3',
      actorId: 'caller',
      action: 'end',
    );
    expect(status, CallReconcileStatus.applied);
    expect(attempts, 3);
  });

  test('persistent failure after max attempts returns deferred', () async {
    var attempts = 0;
    CallSessionReconcile.fakeAdvance = (id, action) async {
      attempts++;
      throw TimeoutException('timeout');
    };
    final status = await CallSessionReconcile.applyTerminal(
      callId: 'call-4',
      actorId: 'caller',
      action: 'end',
    );
    expect(status, CallReconcileStatus.deferred);
    expect(attempts, CallSessionReconcile.maxAttempts);
  });

  test('empty actor id is never sent to the server', () async {
    var forwarded = false;
    CallSessionReconcile.fakeAdvance = (id, action) async {
      forwarded = true;
      return record(id, CallStatus.completed);
    };
    final status = await CallSessionReconcile.applyTerminal(
      callId: 'call-5',
      actorId: '',
      action: 'end',
    );
    expect(status, CallReconcileStatus.deferred);
    expect(forwarded, isFalse);
  });

  test('looksOpen reflects non-terminal call rows', () {
    expect(
      CallSessionReconcile.looksOpen(record('a', CallStatus.ringing)),
      isTrue,
    );
    expect(
      CallSessionReconcile.looksOpen(record('b', CallStatus.connected)),
      isTrue,
    );
    expect(
      CallSessionReconcile.looksOpen(record('c', CallStatus.completed)),
      isFalse,
    );
  });
}
