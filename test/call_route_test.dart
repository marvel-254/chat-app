import 'package:bro_chat/models/call_record.dart';
import 'package:bro_chat/services/call_route.dart';
import 'package:flutter_test/flutter_test.dart';

CallRecord _record({
  String status = 'ringing',
  String conversation = 'conversation-1',
}) =>
    CallRecord({
      'id': 'call-1',
      'conversation_id': conversation,
      'caller_id': 'caller',
      'callee_id': 'callee',
      'video': true,
      'status': status,
      'started_at': '2026-12-28T10:00:00.000Z',
      'expires_at': '2026-12-28T10:01:00.000Z',
      'connected_at': null,
      'ended_at': status == 'ringing' ? null : '2026-12-28T10:00:20.000Z',
    });

void main() {
  test('only a missing row with a cached peer can start a new outgoing call', () {
    expect(
      shouldStartNewOutgoingCall(
        record: null,
        outgoing: true,
        hasInitialPeer: true,
      ),
      isTrue,
    );
    expect(
      shouldStartNewOutgoingCall(
        record: _record(),
        outgoing: true,
        hasInitialPeer: true,
      ),
      isFalse,
    );
    expect(
      shouldStartNewOutgoingCall(
        record: null,
        outgoing: false,
        hasInitialPeer: true,
      ),
      isFalse,
    );
    expect(
      shouldStartNewOutgoingCall(
        record: null,
        outgoing: true,
        hasInitialPeer: false,
      ),
      isFalse,
    );
  });

  test('restores caller and callee direction from the authoritative record', () {
    final outgoing = resolveCallRoute(_record(), 'caller', 'conversation-1');
    expect(outgoing?.peerId, 'callee');
    expect(outgoing?.outgoing, isTrue);
    expect(outgoing?.record.video, isTrue);

    final incoming = resolveCallRoute(_record(), 'callee', 'conversation-1');
    expect(incoming?.peerId, 'caller');
    expect(incoming?.outgoing, isFalse);
  });

  test('rejects missing, terminal, foreign, and mismatched calls', () {
    expect(resolveCallRoute(null, 'caller', 'conversation-1'), isNull);
    expect(resolveCallRoute(_record(), null, 'conversation-1'), isNull);
    expect(resolveCallRoute(_record(), 'stranger', 'conversation-1'), isNull);
    expect(
      resolveCallRoute(_record(), 'caller', 'another-conversation'),
      isNull,
    );
    expect(
      resolveCallRoute(_record(status: 'completed'), 'caller', 'conversation-1'),
      isNull,
    );
    // WebRTC cannot reuse an old SDP session without renegotiation. LiveKit
    // can rejoin its room when restoration is explicitly enabled.
    for (final status in ['accepted', 'connected']) {
      expect(
        resolveCallRoute(_record(status: status), 'caller', 'conversation-1'),
        isNull,
      );
      expect(
        resolveCallRoute(
          _record(status: status),
          'caller',
          'conversation-1',
          allowActive: true,
        )?.record.status,
        CallStatus.values.byName(status),
      );
    }
  });
}
