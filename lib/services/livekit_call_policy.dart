import '../models/call_record.dart';
import 'call_media_failure.dart';
import 'call_state_machine.dart';

/// Pure call lifecycle decisions shared by the LiveKit screen.
class LiveKitCallPolicy {
  const LiveKitCallPolicy._();

  static bool isCalleeRinging({
    required bool outgoing,
    required CallPhase phase,
  }) =>
      !outgoing && phase == CallPhase.incoming;

  static String endAction({
    required bool outgoing,
    required CallPhase phase,
  }) =>
      isCalleeRinging(outgoing: outgoing, phase: phase) ? 'reject' : 'end';

  static CallEndReason endReason({
    required bool outgoing,
    required CallPhase phase,
  }) =>
      isCalleeRinging(outgoing: outgoing, phase: phase)
          ? CallEndReason.rejected
          : CallEndReason.normalHangup;

  static CallPhase terminalPhase(CallStatus status) =>
      status == CallStatus.failed ? CallPhase.failed : CallPhase.ended;

  static CallEndReason terminalReason(CallStatus status) => switch (status) {
        CallStatus.rejected => CallEndReason.rejected,
        CallStatus.cancelled => CallEndReason.cancelled,
        CallStatus.busy => CallEndReason.busy,
        CallStatus.missed => CallEndReason.timeout,
        CallStatus.failed => CallEndReason.networkFailure,
        _ => CallEndReason.normalHangup,
      };

  static String? terminalError(CallStatus status, {required bool outgoing}) =>
      switch (status) {
        CallStatus.completed => null,
        CallStatus.rejected => 'Call declined',
        CallStatus.cancelled => 'Call ended',
        CallStatus.busy => 'User is busy',
        CallStatus.missed => outgoing ? 'No answer.' : 'Missed call',
        CallStatus.failed => 'Call unavailable',
        _ => 'Call ended',
      };

  static String cameraWarning(CallMediaFailure failure) {
    final friendly =
        failure.message.replaceAll('camera and microphone', 'camera');
    return 'Camera unavailable. Continuing with audio only. $friendly';
  }
}
