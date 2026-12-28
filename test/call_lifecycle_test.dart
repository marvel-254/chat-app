import 'package:bro_chat/models/call_record.dart';
import 'package:bro_chat/services/call_lifecycle.dart';
import 'package:bro_chat/models/call_exception.dart';
import 'package:bro_chat/services/call_session_reconcile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';

CallRecord record(String id, CallStatus status) => CallRecord({
      'id': id,
      'conversation_id': 'conversation-$id',
      'caller_id': 'caller',
      'callee_id': 'callee',
      'video': false,
      'status': status.name,
      'started_at': '2026-12-20T10:00:00.000Z',
      'expires_at': '2026-12-20T10:02:00.000Z',
      'connected_at': null,
      'ended_at': status.terminal ? '2026-12-20T10:00:20.000Z' : null,
    });

void main() {
  final lifecycle = CallSessionLifecycle.instance;

  setUpAll(() {
    // Keep the reconcile debug chatter out of the test log; behaviour is
    // asserted on the status/pending counters instead.
    debugPrint = (String? message, {int? wrapWidth}) {};
  });
  setUp(CallSessionReconcile.resetSeams);
  tearDown(() {
    CallSessionReconcile.resetSeams();
    lifecycle.reset('call-1');
    lifecycle.reset('call-2');
    lifecycle.reset('call-3');
    lifecycle.reset('call-4');
    lifecycle.reset('call-5');
    lifecycle.reset('call-6');
  });

  test('beginPrompt suppresses a duplicate prompt per call id', () {
    expect(lifecycle.beginPrompt('call-1'), isTrue);
    expect(lifecycle.beginPrompt('call-1'), isFalse);
    lifecycle.endPrompt('call-1');
    expect(lifecycle.beginPrompt('call-1'), isTrue);
    lifecycle.endPrompt('call-1');
  });

  test('background clears prompts but keeps pending terminal actions', () async {
    expect(lifecycle.beginPrompt('call-1'), isTrue);
    var applied = false;
    CallSessionReconcile.fakeAdvance = (id, action) async {
      applied = true;
      return record(id, CallStatus.completed);
    };
    CallSessionReconcile.fakeGet =
        (id) async => record(id, CallStatus.completed);
    lifecycle.queueTerminal('call-2', 'caller', 'end');
    lifecycle.onBackground();
    // Prompt is gone so a re-show is allowed after resume.
    expect(lifecycle.beginPrompt('call-1'), isTrue);
    lifecycle.endPrompt('call-1');
    // Pending action survives background, then reconciles on foreground.
    expect(lifecycle.hasPending('call-2'), isTrue);
    lifecycle.onForeground();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(applied, isTrue);
    expect(lifecycle.hasPending('call-2'), isFalse);
  });

  test('queueTerminal reconciles immediately when online', () async {
    var applied = false;
    CallSessionReconcile.fakeAdvance = (id, action) async {
      applied = true;
      return record(id, CallStatus.completed);
    };
    lifecycle.queueTerminal('call-3', 'caller', 'end');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(applied, isTrue);
    expect(lifecycle.hasPending('call-3'), isFalse);
  });

  test('a non-retryable rejected action is dropped from the queue', () async {
    // reject against an accepted call: guard raises, but the row is NOT
    // terminal -> the reconciler returns `rejected` (no row surfaced).
    CallSessionReconcile.fakeAdvance = (id, action) async {
      throw const CallException('Call is no longer ringing', code: '42501');
    };
    // Row stays non-terminal (accepted) so the result is `rejected`, not
    // `alreadyTerminal`.
    CallSessionReconcile.fakeGet = (id) async => record(id, CallStatus.accepted);

    lifecycle.queueTerminal('call-4', 'callee', 'reject');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    // Must NOT be retried by the periodic timer: the entry is gone.
    expect(lifecycle.hasPending('call-4'), isFalse);
  });

  test('overlapping reconciliation does not duplicate a terminal write', () async {
    final started = Completer<void>();
    final release = Completer<void>();
    var attempts = 0;
    CallSessionReconcile.fakeAdvance = (id, action) async {
      attempts++;
      if (!started.isCompleted) started.complete();
      await release.future;
      return record(id, CallStatus.completed);
    };
    CallSessionReconcile.fakeGet =
        (id) async => record(id, CallStatus.completed);
    try {
      lifecycle.queueTerminal('call-6', 'caller', 'end');
      await started.future;
      lifecycle.queueTerminal('call-6', 'caller', 'end');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(attempts, 1);
    } finally {
      release.complete();
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(lifecycle.hasPending('call-6'), isFalse);
  });

  test('a deferred action stays pending for retry on foreground', () async {
    CallSessionReconcile.fakeAdvance = (id, action) async {
      throw TimeoutException('timeout');
    };
    lifecycle.queueTerminal('call-5', 'caller', 'end');
    // Let all three attempts finish; a deferred result must not discard the
    // queued terminal write after the immediate retry loop has completed.
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(lifecycle.hasPending('call-5'), isTrue);

    CallSessionReconcile.fakeAdvance = (id, action) async =>
        record(id, CallStatus.completed);
    CallSessionReconcile.fakeGet =
        (id) async => record(id, CallStatus.completed);
    await lifecycle.onForeground();
    expect(lifecycle.hasPending('call-5'), isFalse);
  });
}
