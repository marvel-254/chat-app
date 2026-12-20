import 'package:bro_chat/models/call_record.dart';
import 'package:bro_chat/services/call_lifecycle.dart';
import 'package:bro_chat/services/call_session_reconcile.dart';
import 'package:flutter_test/flutter_test.dart';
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
}
