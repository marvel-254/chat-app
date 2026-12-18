import 'package:bro_chat/models/call_record.dart';
import 'package:bro_chat/services/call_media_failure.dart';
import 'package:bro_chat/services/call_state_machine.dart';
import 'package:bro_chat/services/livekit_call_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('callee ringing uses reject; caller ringing or accepted uses end', () {
    expect(
      LiveKitCallPolicy.endAction(outgoing: false, phase: CallPhase.incoming),
      'reject',
    );
    expect(
      LiveKitCallPolicy.endReason(outgoing: false, phase: CallPhase.incoming),
      CallEndReason.rejected,
    );
    expect(
      LiveKitCallPolicy.endAction(outgoing: true, phase: CallPhase.ringing),
      'end',
    );
    expect(
      LiveKitCallPolicy.endAction(outgoing: false, phase: CallPhase.accepted),
      'end',
    );
  });

  test('server terminal statuses map to correct phase, reason and message', () {
    expect(
        LiveKitCallPolicy.terminalPhase(CallStatus.completed), CallPhase.ended);
    expect(
        LiveKitCallPolicy.terminalPhase(CallStatus.failed), CallPhase.failed);
    expect(
        LiveKitCallPolicy.terminalReason(CallStatus.busy), CallEndReason.busy);
    expect(LiveKitCallPolicy.terminalReason(CallStatus.missed),
        CallEndReason.timeout);
    expect(LiveKitCallPolicy.terminalReason(CallStatus.rejected),
        CallEndReason.rejected);
    expect(
        LiveKitCallPolicy.terminalError(CallStatus.completed, outgoing: true),
        isNull);
    expect(LiveKitCallPolicy.terminalError(CallStatus.missed, outgoing: true),
        'No answer.');
    expect(LiveKitCallPolicy.terminalError(CallStatus.missed, outgoing: false),
        'Missed call');
    expect(LiveKitCallPolicy.terminalError(CallStatus.busy, outgoing: true),
        'User is busy');
  });

  test('camera warning rewrites generic media guidance to camera-only', () {
    final failure = describeMediaError('NotAllowedError', video: true);
    final warning = LiveKitCallPolicy.cameraWarning(failure);
    expect(warning, contains('audio only'));
    expect(warning, isNot(contains('camera and microphone')));
    expect(warning.toLowerCase(), contains('camera'));
  });
}
