import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/call_exception.dart';
import 'call_media_failure.dart';
import 'calls.dart';
import 'livekit_call_policy.dart';
import 'supabase.dart';

/// Outcome of enabling initial LiveKit media.
class LiveKitMediaOutcome {
  const LiveKitMediaOutcome({this.audioFailure, this.cameraFailure});

  final CallMediaFailure? audioFailure;
  final CallMediaFailure? cameraFailure;

  bool get usable => audioFailure == null;
  bool get cameraAvailable => cameraFailure == null;
  String? get warning => cameraFailure == null
      ? null
      : LiveKitCallPolicy.cameraWarning(cameraFailure!);
}

/// Result of a successful LiveKit room join.
class LiveKitCallSession {
  const LiveKitCallSession({
    required this.room,
    required this.callId,
    this.mediaWarning,
    this.cameraAvailable = true,
  });

  final Room room;
  final String callId;
  final String? mediaWarning;
  final bool cameraAvailable;
}

/// LiveKit-backed call service.
/// Replaces the P2P WebRTC + Supabase Realtime signaling with LiveKit SFU.
/// Keeps call history/records via existing Calls service.
class LiveKitCalls {
  static const _timeout = Duration(seconds: 15);
  static const _functionName = 'livekit-token';

  /// Join the LiveKit room for a call already created/accepted by the screen.
  ///
  /// Token issuance is bound to [callId] on the server; the room name and
  /// publish permissions are derived from that authoritative call record.
  static Future<LiveKitCallSession> join({
    required String callId,
    required bool video,
  }) async {
    final tokenResp = await _fetchToken(callId: callId);
    if (tokenResp.error != null) {
      throw CallException(tokenResp.error!, code: 'LK_TOKEN');
    }
    final serverUrl = tokenResp.serverUrl;
    final token = tokenResp.token;
    if (serverUrl == null || token == null) {
      throw const CallException('Invalid token response', code: 'LK_TOKEN');
    }

    final room = Room(
      roomOptions: RoomOptions(adaptiveStream: true, dynacast: true),
    );
    try {
      await room.prepareConnection(serverUrl, token).timeout(_timeout);
      await room.connect(serverUrl, token).timeout(_timeout);
    } catch (e) {
      await _disconnectQuietly(room);
      throw CallException('Failed to join call: $e', code: 'LK_CONNECT');
    }

    final media = await enableInitialMedia(
      video: video,
      enableMicrophone: () async {
        await _requestNativePermission(Permission.microphone, 'Microphone');
        final local = room.localParticipant;
        if (local == null) throw StateError('No local participant');
        await local.setMicrophoneEnabled(true);
      },
      enableCamera: () async {
        // Camera denial is handled by enableInitialMedia so a video call can
        // continue with the microphone already connected.
        await _requestNativePermission(Permission.camera, 'Camera');
        final local = room.localParticipant;
        if (local == null) throw StateError('No local participant');
        await local.setCameraEnabled(true);
      },
    );
    if (!media.usable) {
      await _disconnectQuietly(room);
      throw CallException(
        media.audioFailure!.message,
        code: 'LK_MEDIA',
      );
    }

    return LiveKitCallSession(
      room: room,
      callId: callId,
      mediaWarning: media.warning,
      cameraAvailable: media.cameraAvailable,
    );
  }

  /// Enables microphone first, then camera independently so a camera failure
  /// falls back to audio-only instead of skipping microphone permission.
  @visibleForTesting
  static Future<LiveKitMediaOutcome> enableInitialMedia({
    required bool video,
    required Future<void> Function() enableMicrophone,
    required Future<void> Function() enableCamera,
  }) async {
    CallMediaFailure? audioFailure;
    try {
      await enableMicrophone();
    } catch (e) {
      audioFailure = describeMediaError(e, video: false);
    }
    if (audioFailure != null) {
      return LiveKitMediaOutcome(audioFailure: audioFailure);
    }

    CallMediaFailure? cameraFailure;
    if (video) {
      try {
        await enableCamera();
      } catch (e) {
        cameraFailure = describeMediaError(e, video: true);
      }
    }
    return LiveKitMediaOutcome(cameraFailure: cameraFailure);
  }

  /// Requests native runtime access before LiveKit captures a device. Web
  /// browsers own their permission prompt through getUserMedia.
  static Future<void> _requestNativePermission(
    Permission permission,
    String label,
  ) async {
    if (kIsWeb) return;
    await ensurePermissionGranted(
      label: label,
      request: () async => (await permission.request()).isGranted,
    );
  }

  /// Kept separate from platform APIs so permission denial and the audio-only
  /// fallback can be regression-tested without a device.
  @visibleForTesting
  static Future<void> ensurePermissionGranted({
    required String label,
    required Future<bool> Function() request,
  }) async {
    if (await request()) return;
    throw CallException(
      '$label permission was not granted. Allow $label access in system '
      'settings and try again.',
      code: 'LK_PERMISSION',
    );
  }

  /// Disconnect and dispose the room, then optionally advance the call record.
  static Future<void> leave({
    required Room room,
    required String callId,
    String? action = 'end',
  }) async {
    await _disconnectQuietly(room);
    if (action == null) return;
    try {
      await Calls.advance(callId, action);
    } catch (e) {
      debugPrint('Call end record failed: $e');
    }
  }

  static Future<void> _disconnectQuietly(Room room) async {
    try {
      await room.disconnect();
    } catch (e) {
      debugPrint('LiveKit disconnect failed: $e');
    }
    try {
      // disconnect() tears down the transport, while dispose() also releases
      // the room engine, listeners, and any remaining capture resources.
      await room.dispose();
    } catch (e) {
      debugPrint('LiveKit room disposal failed: $e');
    }
  }

  /// Toggle camera (called from UI).
  static Future<void> setCameraEnabled(Room room, bool enabled) async {
    final local = room.localParticipant;
    if (local == null) return;
    await local.setCameraEnabled(enabled);
  }

  static Future<void> setMicrophoneEnabled(Room room, bool enabled) async {
    final local = room.localParticipant;
    if (local == null) return;
    await local.setMicrophoneEnabled(enabled);
  }

  /// Route call audio to the loudspeaker (or preferred output).
  static Future<void> setSpeakerEnabled(bool enabled) =>
      AudioManager.instance.setSpeakerOutputPreferred(enabled);

  /// Fetch LiveKit token from edge function.
  static Future<_TokenResponse> _fetchToken({required String callId}) async {
    final client = Supa.client;
    final session = client.auth.currentSession;
    if (session == null) return _TokenResponse(error: 'Not authenticated');

    try {
      final response = await client.functions
          .invoke(_functionName, body: {'callId': callId}).timeout(_timeout);

      final data = response.data;
      if (data is Map && data['token'] is String) {
        return _TokenResponse(
          token: data['token'] as String,
          serverUrl: data['serverUrl'] as String?,
        );
      }
      final message = data is Map ? data['error'] as String? : null;
      return _TokenResponse(error: message ?? 'Invalid token response');
    } catch (e) {
      return _TokenResponse(error: 'Token fetch failed: $e');
    }
  }
}

class _TokenResponse {
  final String? token;
  final String? serverUrl;
  final String? error;

  _TokenResponse({this.token, this.serverUrl, this.error});
}
