import 'dart:async';

import 'package:flutter/material.dart' hide ConnectionState;
import 'package:livekit_client/livekit_client.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthState;

import '../models/call_exception.dart';
import '../models/call_record.dart';
import '../models/profile.dart';
import '../services/call_state_machine.dart';
import '../services/calls.dart';
import '../services/livekit_call_policy.dart';
import '../services/livekit_calls.dart';
import '../services/supabase.dart';
import 'chat/widgets/avatar.dart';

/// LiveKit-backed call screen. Mirrors CallScreen UX but uses LiveKit SFU.
class LiveKitCallScreen extends StatefulWidget {
  const LiveKitCallScreen({
    super.key,
    required this.conversationId,
    required this.peer,
    required this.callId,
    required this.video,
    required this.outgoing,
    this.autoAccept = false,
    this.initialRecord,
  });

  final String conversationId;
  final Profile peer;
  final String callId;
  final bool video;
  final bool outgoing;
  final bool autoAccept;
  /// Existing server state used when restoring a call route.
  final CallRecord? initialRecord;

  @override
  State<LiveKitCallScreen> createState() => _LiveKitCallScreenState();
}

class _LiveKitCallScreenState extends State<LiveKitCallScreen> {
  Room? _room;
  EventsListener<RoomEvent>? _roomListener;
  final _clock = Stopwatch();
  Timer? _ticker, _poll, _deadline;
  StreamSubscription<AuthState>? _auth;
  bool _muted = false;
  bool _cameraOff = false;
  bool _cameraUnavailable = false;
  bool _speaker = false;
  bool _audioPlaybackBlocked = false;
  bool _joining = false;
  bool _accepting = false;
  bool _finishing = false;
  bool _finishRequested = false;
  bool _allowPop = false;
  bool _polling = false;
  bool _serverConnectedReported = false;
  bool _reportingConnected = false;
  String _status = 'Preparing…';
  late final CallStateMachine _machine;
  late final String _myId;
  DateTime? _lastHeartbeat;

  CallStateMachine get machine => _machine;
  bool get _finished => _machine.state.isTerminal;
  String get _peerId => widget.peer.id;
  bool get _everConnected => _clock.isRunning;
  bool get _videoActive => widget.video && !_cameraUnavailable;

  @override
  void initState() {
    super.initState();
    _myId = Supa.currentUser?.id ?? '';
    final restored = widget.initialRecord;
    final restoredActive = restored != null &&
        (restored.status == CallStatus.accepted ||
            restored.status == CallStatus.connected);
    _machine = CallStateMachine(
      initial: restoredActive
          ? CallPhase.accepted
          : widget.outgoing
              ? CallPhase.outgoing
              : CallPhase.incoming,
    );
    _status = widget.outgoing ? 'Calling…' : 'Incoming call';
    _auth = Supa.authStateChanges.listen((_) {
      if (Supa.currentUser?.id != _myId) unawaited(_handleAccountChange());
    });

    if (widget.outgoing) {
      _armDeadline(const Duration(seconds: 30), 'Could not prepare the call.');
      unawaited(_startOutgoing());
    } else if (widget.autoAccept || restoredActive) {
      _armDeadline(const Duration(seconds: 52), 'No answer.');
      unawaited(_accept());
    } else {
      _armDeadline(const Duration(seconds: 52), 'No answer.');
      _startPolling();
    }
  }

  void _safeTransition(CallPhase phase, {CallEndReason? reason}) {
    if (_machine.state.phase == phase || _finished) return;
    try {
      _machine.transition(phase, reason: reason);
    } on InvalidCallTransition catch (e) {
      debugPrint('LiveKit invalid transition: $e');
    }
  }

  void _armDeadline(Duration delay, String error) {
    _deadline?.cancel();
    _deadline = Timer(delay, () {
      if (!mounted || _finishing || _finished) return;
      unawaited(
        _finish(
          action: _endingAction(),
          error: error,
          phase: CallPhase.failed,
          reason: _machine.reasonFor(error),
        ),
      );
    });
  }

  String _endingAction() => LiveKitCallPolicy.endAction(
        outgoing: widget.outgoing,
        phase: _machine.state.phase,
      );

  CallEndReason _endingReason() => LiveKitCallPolicy.endReason(
        outgoing: widget.outgoing,
        phase: _machine.state.phase,
      );

  Future<void> _startOutgoing() async {
    try {
      final record = widget.initialRecord ??
          await Calls.start(
            widget.callId,
            widget.conversationId,
            _peerId,
            widget.video,
          );
      if (!mounted || _finishing || _finished) {
        unawaited(_advanceQuietly('end'));
        return;
      }
      _applyRecord(record);
      if (_finished || _finishing) return;
      _startPolling();
      await _join();
    } catch (e) {
      if (!mounted || _finishing || _finished) return;
      final message = _errorText(e);
      _showError('Could not start call: $message');
      await _finish(
        action: _endingAction(),
        error: message,
        phase: CallPhase.failed,
        reason: _machine.reasonFor(message),
      );
    }
  }

  Future<void> _join() async {
    if (_joining || _finishing || _finished) return;
    _joining = true;
    try {
      if (mounted) {
        setState(() => _status = widget.outgoing ? 'Calling…' : 'Connecting…');
      }
      final result = await LiveKitCalls.join(
        callId: widget.callId,
        video: widget.video,
      );
      if (!mounted || _finishing || _finished) {
        unawaited(LiveKitCalls.leave(
          room: result.room,
          callId: widget.callId,
          action: null,
        ));
        return;
      }
      _room = result.room;
      _cameraUnavailable = !result.cameraAvailable;
      if (_cameraUnavailable) _cameraOff = true;
      _setupRoomListeners();
      _resumeRemoteAudioIfPresent();
      if (widget.outgoing && _machine.state.phase == CallPhase.outgoing) {
        _safeTransition(CallPhase.ringing);
        _armDeadline(const Duration(seconds: 52), 'No answer.');
      }
      _syncMediaState();
      _updateStatus();
      final warning = result.mediaWarning;
      if (warning != null) _showError(warning);
      if (_room?.remoteParticipants[_peerId] != null) {
        _markConnected();
      }
    } catch (e) {
      if (!mounted || _finishing || _finished) return;
      final message = e is CallException ? e.message : 'Failed to join: $e';
      final phase = CallPhase.failed;
      final reason = _machine.reasonFor(message);
      _safeTransition(phase, reason: reason);
      _updateStatus();
      _showError(message);
      await _finish(
        action: _endingAction(),
        error: message,
        phase: phase,
        reason: reason,
      );
    } finally {
      _joining = false;
    }
  }

  void _setupRoomListeners() {
    final room = _room;
    if (room == null) return;
    _roomListener = room.createListener()
      ..on<ParticipantConnectedEvent>((event) {
        if (!mounted || event.participant.identity != _peerId) return;
        _markConnected();
      })
      ..on<ParticipantDisconnectedEvent>((event) {
        if (!mounted ||
            event.participant.identity != _peerId ||
            _finishing ||
            _finished) {
          return;
        }
        unawaited(_finish(
          action: 'end',
          phase: CallPhase.ended,
          reason: CallEndReason.normalHangup,
        ));
      })
      ..on<LocalTrackPublishedEvent>((_) => _syncMediaState())
      ..on<LocalTrackUnpublishedEvent>((_) => _syncMediaState())
      ..on<TrackMutedEvent>((_) => _mediaChanged())
      ..on<TrackUnmutedEvent>((_) => _mediaChanged())
      ..on<TrackPublishedEvent>((_) => _refresh())
      ..on<TrackUnpublishedEvent>((_) => _refresh())
      ..on<TrackSubscribedEvent>((event) {
        if (event.participant.identity == _peerId &&
            event.publication.kind == TrackType.AUDIO) {
          unawaited(_resumeAudio());
        }
        _refresh();
      })
      ..on<TrackUnsubscribedEvent>((_) => _refresh())
      ..on<AudioPlaybackStatusChanged>((event) {
        if (!mounted || _finishing || _finished) return;
        setState(() => _audioPlaybackBlocked = !event.isPlaying);
      })
      ..on<RoomReconnectingEvent>((_) {
        if (!mounted || _finishing || _finished) return;
        _safeTransition(CallPhase.reconnecting);
        if (_finished) {
          unawaited(_finish(
            action: 'fail',
            error: 'Connection lost',
            phase: CallPhase.failed,
            reason: CallEndReason.networkFailure,
          ));
          return;
        }
        _updateStatus();
      })
      ..on<RoomReconnectedEvent>((_) {
        if (!mounted || _finishing || _finished) return;
        _safeTransition(CallPhase.connected);
        _syncMediaState();
        _updateStatus();
      })
      ..on<RoomDisconnectedEvent>((event) {
        if (!mounted || _finishing || _finished) return;
        if (event.reason == DisconnectReason.clientInitiated) {
          unawaited(_finish(
            action: 'end',
            phase: CallPhase.ended,
            reason: CallEndReason.normalHangup,
          ));
        } else {
          unawaited(_finish(
            action: 'fail',
            error: 'Connection lost',
            phase: CallPhase.failed,
            reason: CallEndReason.networkFailure,
          ));
        }
      });
  }

  void _refresh() {
    if (mounted && !_finishing) setState(() {});
  }

  void _resumeRemoteAudioIfPresent() {
    final room = _room;
    if (room == null) return;
    for (final participant in room.remoteParticipants.values) {
      if (participant.identity != _peerId) continue;
      final hasAudio = participant.audioTrackPublications.any(
        (publication) => publication.subscribed && publication.track != null,
      );
      if (hasAudio) {
        unawaited(_resumeAudio());
        return;
      }
    }
  }

  Future<void> _resumeAudio() async {
    final room = _room;
    if (room == null) return;
    await room.startAudio();
    if (!mounted || _finishing || _finished) return;
    setState(() => _audioPlaybackBlocked = !room.canPlaybackAudio);
  }

  void _mediaChanged() {
    if (!mounted || _finishing) return;
    _syncMediaState();
    setState(() {});
  }

  void _syncMediaState() {
    if (!mounted) return;
    final local = _room?.localParticipant;
    var muted = _muted;
    var cameraOff = _cameraOff;
    if (local != null) {
      final audio = local.audioTrackPublications;
      muted = audio.isEmpty || audio.every((p) => p.muted || p.track == null);
      final video = local.videoTrackPublications;
      cameraOff = _cameraUnavailable ||
          video.isEmpty ||
          video.every((p) => p.muted || p.track == null);
    }
    if (muted == _muted && cameraOff == _cameraOff) return;
    setState(() {
      _muted = muted;
      _cameraOff = cameraOff;
    });
  }

  void _markConnected() {
    if (_finishing || _finished) return;
    _safeTransition(CallPhase.connected);
    if (!_clock.isRunning) _clock.start();
    unawaited(_reportConnected());
    _startClock();
    _updateStatus();
  }

  Future<void> _reportConnected() async {
    if (_reportingConnected || _finishing || _finished) return;
    _reportingConnected = true;
    try {
      final record = await Calls.advance(widget.callId, 'connected');
      if (!mounted || _finishing || _finished) return;
      _serverConnectedReported = true;
      _lastHeartbeat = DateTime.now();
      _applyRecord(record);
    } catch (e) {
      debugPrint('LiveKit connected report failed: $e');
    } finally {
      _reportingConnected = false;
    }
  }

  void _startClock() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _finishing) return;
      if (_machine.state.phase != CallPhase.connected) return;
      _updateStatus();
    });
  }

  void _startPolling() {
    if (_poll != null || _finishing || _finished) return;
    _poll = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_refreshServerState()),
    );
    unawaited(_refreshServerState());
  }

  Future<void> _refreshServerState() async {
    if (_polling || _finishing || _finished || !mounted) return;
    _polling = true;
    try {
      final connected = _everConnected;
      final heartbeatDue = connected &&
          (_lastHeartbeat == null ||
              DateTime.now().difference(_lastHeartbeat!) >=
                  const Duration(seconds: 20));
      final action = connected
          ? (!_serverConnectedReported
              ? 'connected'
              : (heartbeatDue ? 'heartbeat' : 'refresh'))
          : 'refresh';
      final record = await Calls.advance(widget.callId, action);
      if (!mounted || _finishing || _finished) return;
      if (action == 'connected' || action == 'heartbeat') {
        _serverConnectedReported = true;
        _lastHeartbeat = DateTime.now();
      }
      _applyRecord(record);
    } catch (e) {
      debugPrint('LiveKit state refresh failed: $e');
    } finally {
      _polling = false;
    }
  }

  void _applyRecord(CallRecord record) {
    if (_finishing || _finished) return;
    if (record.status.terminal) {
      final phase = LiveKitCallPolicy.terminalPhase(record.status);
      final reason = LiveKitCallPolicy.terminalReason(record.status);
      final error = LiveKitCallPolicy.terminalError(
        record.status,
        outgoing: widget.outgoing,
      );
      unawaited(_finish(
        phase: phase,
        reason: reason,
        error: error,
      ));
      return;
    }

    switch (record.status) {
      case CallStatus.ringing:
        if (widget.outgoing && _machine.state.phase == CallPhase.outgoing) {
          _safeTransition(CallPhase.ringing);
          _armDeadline(const Duration(seconds: 52), 'No answer.');
          _updateStatus();
        }
        break;
      case CallStatus.accepted:
        if (_machine.state.phase != CallPhase.accepted &&
            _machine.state.phase != CallPhase.connected &&
            _machine.state.phase != CallPhase.reconnecting) {
          _safeTransition(CallPhase.accepted);
          _armDeadline(
            const Duration(seconds: 35),
            'Could not connect the call.',
          );
          _updateStatus();
        }
        break;
      case CallStatus.connected:
        // The database records another participant's connected report. Only
        // LiveKit participant/track events prove that this device has media.
        break;
      default:
        break;
    }
  }

  void _updateStatus() {
    if (!mounted) return;
    final s = _machine.state;
    final status = switch (s.phase) {
      CallPhase.outgoing => 'Calling…',
      CallPhase.incoming => 'Incoming call',
      CallPhase.ringing => widget.outgoing ? 'Ringing…' : 'Connecting…',
      CallPhase.accepted => 'Connecting…',
      CallPhase.connected =>
        '${_clock.elapsed.inMinutes}:${(_clock.elapsed.inSeconds % 60).toString().padLeft(2, '0')}',
      CallPhase.ended => _endedText(s.endReason),
      CallPhase.failed => 'Failed: ${s.endReason?.name ?? 'unknown'}',
      CallPhase.reconnecting => 'Reconnecting…',
    };
    setState(() => _status = status);
  }

  String _endedText(CallEndReason? r) {
    return switch (r) {
      CallEndReason.cancelled => 'Cancelled',
      CallEndReason.rejected => 'Rejected',
      CallEndReason.networkFailure => 'Connection lost',
      CallEndReason.normalHangup => 'Ended by ${widget.peer.label}',
      CallEndReason.busy => 'Busy',
      CallEndReason.timeout => 'Timed out',
      CallEndReason.permissionDenied => 'Permission denied',
      null => 'Ended',
    };
  }

  String _errorText(Object error) =>
      error is CallException ? error.message : error.toString();

  Future<void> _advanceQuietly(String action) async {
    try {
      await Calls.advance(widget.callId, action);
    } catch (e) {
      debugPrint('Call state update failed ($action): $e');
    }
  }

  void _popWhenFinished() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route?.isCurrent == true) {
      Navigator.of(context).maybePop();
    } else if (route?.isActive == true) {
      route!.navigator?.removeRoute(route);
    }
  }

  Future<void> _finish({
    String? action,
    String? error,
    CallEndReason? reason,
    CallPhase? phase,
    bool navigate = true,
  }) async {
    if (_finishRequested) return;
    _finishRequested = true;
    _finishing = true;
    if (!_finished) {
      _safeTransition(
        phase ?? (error == null ? CallPhase.ended : CallPhase.failed),
        reason: reason ?? _machine.reasonFor(error),
      );
    }

    _ticker?.cancel();
    _ticker = null;
    _poll?.cancel();
    _poll = null;
    _deadline?.cancel();
    _deadline = null;
    _clock.stop();
    final auth = _auth;
    _auth = null;
    unawaited(auth?.cancel());
    final listener = _roomListener;
    _roomListener = null;
    unawaited(listener?.dispose());
    final room = _room;
    _room = null;
    if (room != null) {
      unawaited(LiveKitCalls.leave(
        room: room,
        callId: widget.callId,
        action: null,
      ));
    }
    if (action != null) unawaited(_advanceQuietly(action));
    if (!navigate) return;

    _allowPop = true;
    if (mounted) {
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _popWhenFinished();
      });
    }
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }

  // UI actions
  Future<void> _toggleMute() async {
    final room = _room;
    if (room == null) return;
    final nextMuted = !_muted;
    try {
      await LiveKitCalls.setMicrophoneEnabled(room, !nextMuted);
      _syncMediaState();
    } catch (e) {
      _showError('Could not toggle microphone: $e');
    }
  }

  Future<void> _toggleCamera() async {
    final room = _room;
    if (room == null || !_videoActive) return;
    final nextOff = !_cameraOff;
    try {
      await LiveKitCalls.setCameraEnabled(room, !nextOff);
      _syncMediaState();
    } catch (e) {
      _showError('Could not toggle camera: $e');
    }
  }

  Future<void> _toggleSpeaker() async {
    final next = !_speaker;
    try {
      await LiveKitCalls.setSpeakerEnabled(next);
      if (mounted) setState(() => _speaker = next);
    } catch (e) {
      _showError('Could not switch audio output: $e');
    }
  }

  Future<void> _endCall() async {
    if (_finishing) return;
    final action = _endingAction();
    final reason = _endingReason();
    _safeTransition(CallPhase.ended, reason: reason);
    _updateStatus();
    await _finish(
      action: action,
      phase: CallPhase.ended,
      reason: reason,
    );
  }

  Future<void> _accept() async {
    if (_accepting || _joining || _finishing || _finished) return;
    _accepting = true;
    try {
      final restored = widget.initialRecord;
      final record = restored != null && restored.status != CallStatus.ringing
          ? restored
          : await Calls.advance(widget.callId, 'accept');
      if (!mounted || _finishing || _finished) {
        if (record.status == CallStatus.accepted) {
          unawaited(_advanceQuietly('end'));
        }
        return;
      }
      _applyRecord(record);
      if (_finished || _finishing) return;
      if (record.status != CallStatus.accepted &&
          record.status != CallStatus.connected) {
        await _finish(
          phase: CallPhase.failed,
          reason: CallEndReason.timeout,
          error: 'Call is no longer available.',
        );
        return;
      }
      _startPolling();
      _updateStatus();
    } catch (e) {
      if (!mounted || _finishing || _finished) return;
      final message = _errorText(e);
      _showError('Could not accept call: $message');
      await _finish(
        action: _endingAction(),
        error: message,
        phase: CallPhase.failed,
        reason: _machine.reasonFor(message),
      );
      return;
    } finally {
      _accepting = false;
    }
    await _join();
  }

  Future<void> _reject() async {
    if (_finishing || _finished) return;
    _safeTransition(CallPhase.ended, reason: CallEndReason.rejected);
    _updateStatus();
    await _finish(
      action: 'reject',
      phase: CallPhase.ended,
      reason: CallEndReason.rejected,
    );
  }

  Future<void> _handleAccountChange() async {
    if (_finishing || _finished) return;
    final action = _endingAction();
    final reason = _endingReason();
    await _finish(action: action, phase: CallPhase.ended, reason: reason);
  }

  Future<void> _handleBack() async {
    if (_finishing || _finished) return;
    if (!widget.outgoing && _machine.state.phase == CallPhase.incoming) {
      await _reject();
    } else {
      await _endCall();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _ticker = null;
    _poll?.cancel();
    _poll = null;
    _deadline?.cancel();
    _deadline = null;
    _clock.stop();
    final auth = _auth;
    _auth = null;
    unawaited(auth?.cancel());
    if (!_finishRequested) {
      final action = _endingAction();
      final reason = _endingReason();
      unawaited(_finish(
        action: action,
        phase: CallPhase.ended,
        reason: reason,
        navigate: false,
      ));
    }
    super.dispose();
  }

  VideoTrack? _remoteVideoTrack() {
    final participant = _room?.remoteParticipants[_peerId];
    if (participant == null) return null;
    for (final publication in participant.videoTrackPublications) {
      if (publication.muted || !publication.subscribed) continue;
      final track = publication.track;
      if (track != null) return track;
    }
    return null;
  }

  VideoTrack? _localVideoTrack() {
    final participant = _room?.localParticipant;
    if (participant == null) return null;
    for (final publication in participant.videoTrackPublications) {
      if (publication.muted) continue;
      final track = publication.track;
      if (track != null) return track;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final peerTrack = _remoteVideoTrack();
    final localTrack = _localVideoTrack();

    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_handleBack());
      },
      child: Scaffold(
        backgroundColor: theme.colorScheme.surface,
        body: SafeArea(
          child: Stack(
            children: [
              // Remote video (full screen)
              if (peerTrack != null)
                Positioned.fill(
                  child: VideoTrackRenderer(peerTrack, fit: VideoViewFit.cover),
                )
              else
                Positioned.fill(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Avatar(
                          name: widget.peer.peerInitial,
                          url: widget.peer.avatarUrl,
                          digitalConfig: widget.peer.avatarConfig,
                          size: 96,
                        ),
                        const SizedBox(height: 16),
                        Text(widget.peer.label,
                            style: theme.textTheme.titleLarge),
                        const SizedBox(height: 8),
                        Text(
                          _status,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              // Local video (PiP)
              if (localTrack != null)
                Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        width: 120,
                        height: 160,
                        child: VideoTrackRenderer(
                          localTrack,
                          fit: VideoViewFit.cover,
                        ),
                      ),
                    ),
                  ),
                ),

              // Top status
              Positioned(
                top: 16,
                left: 16,
                right: 16,
                child: Text(
                  _status,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),

              if (_audioPlaybackBlocked)
                Positioned(
                  bottom: 150,
                  left: 16,
                  right: 16,
                  child: Center(
                    child: FilledButton.icon(
                      onPressed: () => unawaited(_resumeAudio()),
                      icon: const Icon(Icons.volume_up),
                      label: const Text('Tap to enable call audio'),
                    ),
                  ),
                ),

              // Bottom controls
              Positioned(
                bottom: 32,
                left: 0,
                right: 0,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _ControlButton(
                      icon: _muted ? Icons.mic_off : Icons.mic,
                      label: 'Mute',
                      active: _muted,
                      onTap: _toggleMute,
                    ),
                    _ControlButton(
                      icon: Icons.call_end,
                      label: 'End',
                      active: false,
                      destructive: true,
                      onTap: _endCall,
                    ),
                    if (_videoActive)
                      _ControlButton(
                        icon: _cameraOff ? Icons.videocam_off : Icons.videocam,
                        label: 'Camera',
                        active: _cameraOff,
                        onTap: _toggleCamera,
                      ),
                    _ControlButton(
                      icon: _speaker ? Icons.volume_up : Icons.volume_down,
                      label: 'Speaker',
                      active: _speaker,
                      onTap: _toggleSpeaker,
                    ),
                  ],
                ),
              ),

              // Incoming call actions
              if (!widget.outgoing &&
                  (_machine.state.phase == CallPhase.incoming ||
                      _machine.state.phase == CallPhase.ringing))
                Positioned(
                  bottom: 100,
                  left: 0,
                  right: 0,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _ControlButton(
                        icon: Icons.call_end,
                        label: 'Decline',
                        destructive: true,
                        onTap: _reject,
                      ),
                      _ControlButton(
                        icon: Icons.call,
                        label: 'Accept',
                        active: true,
                        onTap: _accept,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = destructive
        ? theme.colorScheme.error
        : active
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurface;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color:
              active ? color.withValues(alpha: 0.2) : theme.colorScheme.surface,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Icon(icon, color: color, size: 28),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(color: color, fontSize: 11)),
      ],
    );
  }
}
