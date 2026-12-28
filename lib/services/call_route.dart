import '../models/call_record.dart';

/// Whether navigation has enough information to create a new outgoing call.
/// An existing row always takes the restoration path, even when a Profile was
/// supplied as an in-memory navigation extra.
bool shouldStartNewOutgoingCall({
  required CallRecord? record,
  required bool outgoing,
  required bool hasInitialPeer,
}) => record == null && outgoing && hasInitialPeer;

/// The validated direction and peer for a restored call route.
class CallRouteTarget {
  const CallRouteTarget({
    required this.record,
    required this.peerId,
    required this.outgoing,
  });

  final CallRecord record;
  final String peerId;
  final bool outgoing;
}

/// Validates route data without trusting query-string identity hints. RLS still
/// remains the final authorization check when the call screen reads the row.
CallRouteTarget? resolveCallRoute(
  CallRecord? record,
  String? userId,
  String conversationId, {
  bool allowActive = false,
}) {
  if (record == null ||
      userId == null ||
      record.conversationId != conversationId ||
      record.status.terminal ||
      // WebRTC SDP is not persisted. Accepted/connected rows cannot be resumed
      // safely by a fresh peer connection without renegotiation. LiveKit can
      // rejoin its room, so callers may explicitly allow active rows.
      (!allowActive &&
          (record.status == CallStatus.accepted ||
              record.status == CallStatus.connected))) {
    return null;
  }
  if (record.callerId == userId) {
    return CallRouteTarget(
      record: record,
      peerId: record.calleeId,
      outgoing: true,
    );
  }
  if (record.calleeId == userId) {
    return CallRouteTarget(
      record: record,
      peerId: record.callerId,
      outgoing: false,
    );
  }
  return null;
}
