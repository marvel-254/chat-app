import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/profile.dart';
import '../models/call_record.dart';
import '../services/call_ice.dart';
import '../services/call_state_machine.dart';
import '../services/call_session_reconcile.dart';
import '../services/call_lifecycle.dart';
import '../services/call_lifecycle_observer.dart';
import '../services/call_media_failure.dart';
import '../services/call_feedback.dart';
import '../services/call_audio.dart'
    if (dart.library.html) '../services/call_audio_web.dart';
import '../call/call_settings.dart';
import '../call/call_interactions.dart';
import '../widgets/call_device_picker.dart';
import '../services/calls.dart';
import '../services/supabase.dart';
import '../theme/app_colors.dart' as app_colors;
import '../ui/motion.dart';
import 'chat/widgets/avatar.dart';

/// One-to-one WebRTC call. Supabase Realtime carries only the SDP/ICE setup;
/// audio and video stay peer-to-peer.
enum _PipCorner { topRight, topLeft, bottomRight, bottomLeft }

class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    required this.conversationId,
    required this.peer,
    required this.callId,
    required this.video,
    required this.outgoing,
    this.initialRecord,
  });
  final String conversationId;
  final Profile peer;
  final String callId;
  final bool video;
  final bool outgoing;
  /// An existing server row when a route is restored after a refresh/deep link.
  /// Null means this is a new outgoing call or a normal incoming prompt.
  final CallRecord? initialRecord;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen>
    with WidgetsBindingObserver, CallLifecycleObserver {
  final _localRenderer = RTCVideoRenderer();
  final _remoteRenderer = RTCVideoRenderer();
  final _pendingCandidates = <RTCIceCandidate>[];
  final _clock = Stopwatch();
  RealtimeChannel? _channel;
  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream, _cameraStream;
  MediaStreamTrack? _videoTrack;
  RTCRtpSender? _videoSender;
  Future<void>? _rendererSetup, _cameraOperation;
  Future<void> _signals = Future.value();
  Timer? _poll, _deadline, _ticker, _recovery, _feedbackDisposeTimer;
  StreamSubscription<AuthState>? _auth;
  StreamSubscription<List<ConnectivityResult>>? _network;
  String? _networkSignature;
  bool _signalingReady = false, _muted = false, _cameraOff = false;
  bool _videoUnavailable = false, _remoteCameraOff = false;
  CallSettings? _callSettings;
  bool _showingQuickReplies = false;
  bool _showingReactions = false;
  final List<CallChatMessage> _callChatMessages = [];
  final ScrollController _callChatScrollController = ScrollController();

  _PipCorner _pipCorner = _PipCorner.topRight;
  Offset? _pipDragOffset;
  final CallFeedback _feedback = CallFeedback();
  bool _feedbackDisposed = false;
  List<CallDeviceEntry> _devices = <CallDeviceEntry>[];
  String? _audioInputId, _audioOutputId, _videoInputId;
  late final CallStateMachine _machine;

  /// The single source of truth for call phase and terminal state.
  CallStateMachine get machine => _machine;
  bool get _videoActive => widget.video && !_videoUnavailable;
  bool get _finished => _machine.state.isTerminal;
  bool get _everConnected => _clock.isRunning;
  int get _restarts => _machine.state.reconnectionAttempts;
  bool _front = true, _canSwitch = false, _switching = false, _speaker = false;
  bool _polling = false,
      _offerPending = false,
      _remoteDescriptionPending = true;
  bool _receivedOffer = false, _offeredInitially = false;
  bool _sessionCreated = false, _serverConnectedReported = false;
  bool _finishing = false;
  bool _turnAvailable = false;
  bool _peerPrepared = false;
  bool _channelSubscribed = false;
  DateTime? _lastHeartbeat;
  String _status = 'Preparing call…';
  late final String _myId;
  late final SupabaseClient _client;
  CallStatus? _serverStatus;
  String get _peerId => widget.peer.id;

  /// Recovery arms consumed within the current disconnect episode. Separate
  /// from `_machine.reconnectionAttempts` (which counts transitions into the
  /// `reconnecting` phase) so the 8s re-arm loop in `_recover` has a hard
  /// ceiling and cannot retry indefinitely within a single episode.
  int _recoverArms = 0;

  @override
  String get callId => widget.callId;

  @override
  String get actorId => _myId;

  @override
  void onCallRowChanged(CallRecord record) {
    if (!mounted || _finished) return;
    if (record.status.terminal) {
      unawaited(_finish(
        error:
            record.status == CallStatus.completed ? null : record.outcome(_myId),
      ));
    }
  }

  @override
  void initState() {
    super.initState();
    _myId = Supa.currentUser!.id;
    _client = Supa.client;
    _machine = CallStateMachine(
      initial: widget.outgoing ? CallPhase.outgoing : CallPhase.incoming,
    );
    WidgetsBinding.instance.addObserver(this);
    _auth = Supa.authStateChanges.listen((_) {
      if (Supa.currentUser?.id != _myId) unawaited(_finish());
    });
    _armDeadline(const Duration(seconds: 30), 'Could not prepare the call.');
    unawaited(_start());
  }

  /// Browsers block remote audio when the video element was created without a
  /// user gesture. Called after each media attachment so playback is retried.
  void _resumeRemotePlayback() {
    if (!kIsWeb || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_finished) resumeRemoteVideoAudio();
    });
  }

  Color get _statusColor {
    if (_status == 'Connected') return app_colors.P.success;
    if (_status == 'Connecting…' ||
        _status.startsWith('Calling') ||
        _status == 'Joining call…' ||
        _status == 'Reconnecting…') {
      return app_colors.P.warning;
    }
    return app_colors.P.error;
  }

  /// Applies a validated phase change; duplicate or reverse transitions are
  /// ignored instead of leaving the UI in an impossible state.
  void _transition(CallPhase phase, {CallEndReason? reason}) {
    if (_machine.state.phase == phase || _finished) return;
    try {
      _machine.transition(phase, reason: reason);
    } on InvalidCallTransition catch (error) {
      _diagnostic('invalid_transition_$error');
    }
  }

  void _armDeadline(Duration delay, String error) {
    _deadline?.cancel();
    _deadline = Timer(
      delay,
      () => unawaited(_finish(action: 'fail', error: error)),
    );
  }

  Future<void> _start() async {
    try {
      _rendererSetup = Future.wait([
        _localRenderer.initialize(),
        _remoteRenderer.initialize(),
      ]).then<void>((_) {});
      await _rendererSetup;
      if (_finished) return;

      // Prepare peer connection and media exactly once.
      await _preparePeerAndMedia();
      if (_finished) return;

      // Subscribe to the signaling channel exactly once.
      await _subscribeSignaling();
      if (_finished) return;

      final restored = widget.initialRecord;
      if (restored != null) {
        final expectedCaller = widget.outgoing ? _myId : _peerId;
        final expectedCallee = widget.outgoing ? _peerId : _myId;
        if (restored.id != widget.callId ||
            // A restored WebRTC session must not have exchanged SDP yet.
            restored.status != CallStatus.ringing ||
            restored.callerId != expectedCaller ||
            restored.calleeId != expectedCallee ||
            restored.conversationId != widget.conversationId ||
            restored.video != widget.video) {
          await _finish(error: 'This call is no longer available.');
          return;
        }
        _sessionCreated = true;
        _signalingReady = true;
        if (!widget.outgoing && restored.status == CallStatus.ringing) {
          final claimed = await Calls.advance(widget.callId, 'accept');
          if (_finished) return;
          if (claimed.status.terminal) {
            _applyRecord(claimed);
            return;
          }
          _transition(CallPhase.accepted);
          _applyRecord(claimed);
        } else {
          if (!widget.outgoing && restored.status != CallStatus.ringing) {
            _transition(CallPhase.accepted);
          }
          _applyRecord(restored);
        }
        if (_finished) return;
      } else if (widget.outgoing) {
        // Caller: create call record and send offer when callee is ready.
        final record = await Calls.start(
          widget.callId,
          widget.conversationId,
          _peerId,
          widget.video,
        );
        _sessionCreated = true;
        if (_finished) {
          unawaited(_advanceQuietly('end'));
          return;
        }
        _applyRecord(record);
        if (_finished) return;
        // Mark signaling ready so the caller can start negotiation as soon as
        // its channel is subscribed and its row exists. Previously this was
        // only set on the callee path, so `_offerInitial()` could never run
        // for the caller. NOTE: the caller must NOT send `ready` here —
        // `signal_bro_call` rejects a caller `ready` while the row is
        // `ringing` (only the callee may send `ready` once accepted), and a
        // throwing send would tear the call down in the catch below. The
        // callee re-broadcasts `ready` from `_refresh` and the caller starts
        // its offer from the accepted-status path / the incoming `ready`.
        _signalingReady = true;
      } else {
        // Callee: validate incoming call, then accept.
        final record = await Calls.get(widget.callId);
        if (_finished) return;
        if (record == null ||
            record.status != CallStatus.ringing ||
            record.calleeId != _myId ||
            record.callerId != _peerId ||
            record.conversationId != widget.conversationId ||
            record.video != widget.video) {
          await _finish(error: 'This call is no longer available.');
          return;
        }
        // Accept the call on the server now that we're fully ready.
        final claimed = await Calls.advance(widget.callId, 'accept');
        _transition(CallPhase.accepted);
        _sessionCreated = claimed.status == CallStatus.accepted;
        if (_finished) {
          if (_sessionCreated) unawaited(_advanceQuietly('end'));
          return;
        }
        _applyRecord(claimed);
        if (_finished) return;
        _signalingReady = true;
      }

      // Start periodic status polling.
      _poll = Timer.periodic(
        const Duration(seconds: 2),
        (_) => unawaited(_refresh()),
      );
      unawaited(_refresh());

      // Network change detection.
      _network = Connectivity().onConnectivityChanged.listen((results) {
        final signature = results.map((e) => e.name).toList()..sort();
        final previous = _networkSignature;
        _networkSignature = signature.join(',');
        if (previous != null &&
            previous != _networkSignature &&
            _everConnected) {
          _diagnostic('network_changed');
          unawaited(_checkNetworkChange());
        }
      });
    } catch (e, st) {
      _diagnostic('start_failed: ${e.runtimeType}');
      debugPrint('Call start failed: $e\n$st');
      await _finish(
        action: 'fail',
        error:
            'Could not start the call. Check your connection and microphone or camera permissions.',
      );
    }
  }

  /// Prepare peer connection, ICE config, and local media exactly once.
  Future<void> _preparePeerAndMedia() async {
    if (_peerPrepared) return;
    _peerPrepared = true;

    // ICE credential issuance can take a network round trip. Start device
    // capture alongside it so TURN setup does not add directly to call setup
    // time. Keep cleanup explicit if relay-only diagnostics fail meanwhile.
    final mediaFuture = _openLocalMedia();
    late final CallIceConfig config;
    try {
      config = await CallIce.configuration(_client);
    } catch (_) {
      try {
        await _releaseStream(await mediaFuture);
      } catch (_) {}
      rethrow;
    }
    if (_finished) {
      try {
        await _releaseStream(await mediaFuture);
      } catch (_) {}
      return;
    }
    // Surface TURN availability to the call state machine / UI.
    _turnAvailable = config.turnAvailable;
    _diagnostic('turn_available_$_turnAvailable');

    RTCPeerConnection pc;
    try {
      pc = await createPeerConnection(config.toMap());
    } catch (_) {
      try {
        await _releaseStream(await mediaFuture);
      } catch (_) {}
      rethrow;
    }
    if (_finished) {
      await _release(() async {
        await pc.close();
        await pc.dispose();
      });
      try {
        await _releaseStream(await mediaFuture);
      } catch (_) {}
      return;
    }
    _peerConnection = pc;
    _diagnostic('peer_connection_created');

    MediaStream stream;
    try {
      stream = await mediaFuture;
    } on CallMediaFailure catch (failure) {
      await _finish(action: 'fail', error: failure.message);
      return;
    } catch (error) {
      final failure = describeMediaError(error, video: widget.video);
      await _finish(action: 'fail', error: failure.message);
      return;
    }
    if (_finished) {
      await _releaseStream(stream);
      return;
    }
    _localStream = stream;
    _localRenderer.srcObject = stream;
    unawaited(_loadDevices());
    for (final track in stream.getTracks()) {
      if (_finished) return;
      final sender = await pc.addTrack(track, stream);
      if (track.kind == 'video') {
        _videoSender = sender;
        _videoTrack = track;
        _front = track.getSettings()['facingMode'] != 'environment';
      }
    }
    if (_videoTrack != null) {
      try {
        _canSwitch = (await Helper.cameras).length > 1;
      } catch (_) {}
    }
    if (_finished) return;

    pc.onTrack = (event) {
      if (!_finished && mounted && event.streams.isNotEmpty) {
        final incoming = event.streams.first;
        setState(() {
          _remoteRenderer.srcObject = incoming;
          _remoteCameraOff = incoming.getVideoTracks().isEmpty ||
              incoming.getVideoTracks().every((track) => !track.enabled);
        });
        _resumeRemotePlayback();
      }
    };
    pc.onIceCandidate = (candidate) {
      if (!_finished && candidate.candidate != null) {
        unawaited(
          _send('ice', {
            'candidate': candidate.candidate,
            'sdpMid': candidate.sdpMid,
            'sdpMLineIndex': candidate.sdpMLineIndex,
          }).catchError((Object _) {}),
        );
      }
    };
    pc.onIceConnectionState = (state) {
      _diagnostic('ice_${state.name}');
      // A degenerate/disconnected candidate pair (e.g. WiFi->cellular handoff,
      // tunneled NAT) is recoverable; renegotiate instead of waiting for the
      // connection state to reach the (native-only) 'failed' arm.
      if (_everConnected &&
          (state == RTCIceConnectionState.RTCIceConnectionStateDisconnected ||
              state == RTCIceConnectionState.RTCIceConnectionStateFailed)) {
        _beginRecovery();
      }
    };
    pc.onConnectionState = (state) {
      if (_finished) return;
      _diagnostic('peer_${state.name}');
      switch (state) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          _deadline?.cancel();
          _recovery?.cancel();
          _recovery = null;
          _transition(CallPhase.connected);
          unawaited(_feedback.stop());
          if (!_everConnected) {
            _clock.start();
            _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
              if (mounted && !_finished) setState(() {});
            });
          }
          _setStatus('Connected');
          if (kDebugMode) unawaited(_reportCandidateType(pc));
          unawaited(_refresh());
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          if (_everConnected) {
            _beginRecovery();
          } else if (state ==
              RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
            unawaited(
              _finish(action: 'fail', error: 'Could not connect the call.'),
            );
          }
        default:
          break;
      }
    };
    pc.onIceGatheringState = (state) {
      _diagnostic('ice_gathering_${state.name}');
    };
    pc.onSignalingState = (state) {
      _diagnostic('signaling_${state.name}');
    };
  }

  /// Subscribe to the private Realtime signaling channel exactly once.
  Future<void> _subscribeSignaling() async {
    if (_channelSubscribed) return;
    _channelSubscribed = true;

    final channel = _client.channel(
      'bro-call:${widget.callId}',
      opts: const RealtimeChannelConfig(private: true),
    );
    _channel = channel;
    _diagnostic('realtime_subscribing');

    final subscribed = Completer<void>();
    channel
        .onBroadcast(
      event: 'signal',
      callback: (payload) {
        _signals = _signals.then((_) => _onSignal(payload)).catchError((
          Object _,
        ) {
          if (!_finished) {
            unawaited(
              _finish(action: 'fail', error: 'Call signaling failed.'),
            );
          }
        });
      },
    )
        .subscribe((status, _) {
      if (status == RealtimeSubscribeStatus.subscribed &&
          !subscribed.isCompleted) {
        _diagnostic('realtime_subscribed');
        subscribed.complete();
      } else if ((status == RealtimeSubscribeStatus.channelError ||
              status == RealtimeSubscribeStatus.timedOut) &&
          !subscribed.isCompleted) {
        subscribed.completeError(Exception('Realtime channel error'));
      }
    });

    try {
      await subscribed.future.timeout(Calls.timeout);
    } on TimeoutException {
      _diagnostic('realtime_subscribe_timeout');
      await _finish(
        action: 'fail',
        error: 'Could not establish call signaling. Please try again.',
      );
      return;
    }
    if (_finished) return;
    _diagnostic('realtime_ready');
  }

  Future<void> _loadDevices() async {
    try {
      final found = await navigator.mediaDevices.enumerateDevices();
      if (!mounted || _finished) return;
      setState(() {
        _devices = found
            .where((device) => device.deviceId.isNotEmpty)
            .map((device) {
              final kind = device.kind;
              final deviceKind = kind == 'audioinput'
                  ? CallDeviceKind.microphone
                  : kind == 'audiooutput'
                      ? CallDeviceKind.speaker
                      : kind == 'videoinput'
                          ? CallDeviceKind.camera
                          : null;
              if (deviceKind == null) return null;
              final selected = deviceKind == CallDeviceKind.microphone
                  ? _audioInputId == device.deviceId
                  : deviceKind == CallDeviceKind.speaker
                      ? _audioOutputId == device.deviceId
                      : _videoInputId == device.deviceId;
              return CallDeviceEntry(
                id: device.deviceId,
                label: device.label,
                kind: deviceKind,
                isSelected: selected,
              );
            })
            .whereType<CallDeviceEntry>()
            .toList();
      });
    } catch (_) {
      // Device labels are unavailable before permission; skip silently.
    }
  }

  Future<void> _openDevicePicker() async {
    final grouped = <CallDeviceKind, List<CallDeviceEntry>>{
      for (final kind in CallDeviceKind.values)
        kind: _devices.where((entry) => entry.kind == kind).toList(),
    };
    await showCallDevicePicker(
      context: context,
      devices: grouped,
      currentMicrophoneId: _audioInputId,
      currentSpeakerId: _audioOutputId,
      currentCameraId: _videoInputId,
      onSelected: (entry) => unawaited(_selectDevice(entry)),
    );
  }

  Future<void> _selectDevice(CallDeviceEntry entry) async {
    if (_finished) return;
    try {
      switch (entry.kind) {
        case CallDeviceKind.speaker:
          await Helper.selectAudioOutput(entry.id);
          setState(() => _audioOutputId = entry.id);
          break;
        case CallDeviceKind.microphone:
          if (kIsWeb) {
            final stream = await navigator.mediaDevices.getUserMedia({
              'audio': {
                'deviceId': {'exact': entry.id}
              },
              'video': false,
            });
            final tracks = stream.getAudioTracks();
            if (tracks.isEmpty) return;
            await _replaceLocalTrack(tracks.first);
          } else {
            await Helper.selectAudioInput(entry.id);
          }
          setState(() => _audioInputId = entry.id);
          break;
        case CallDeviceKind.camera:
          if (kIsWeb) {
            final stream = await navigator.mediaDevices.getUserMedia({
              'audio': false,
              'video': {
                'deviceId': {'exact': entry.id}
              },
            });
            final tracks = stream.getVideoTracks();
            if (tracks.isEmpty) return;
            await _replaceLocalTrack(tracks.first);
            setState(() => _front = false);
          } else {
            final track = _videoTrack;
            if (track != null) {
              final stream = await Helper.switchCamera(
                track,
                entry.id,
                _localStream,
              );
              if (!stream) return;
            }
          }
          setState(() => _videoInputId = entry.id);
          break;
      }
      if (mounted && !_finished) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Using ${entry.label.isEmpty ? 'device' : entry.label}',
            ),
          ),
        );
      }
      unawaited(_loadDevices());
    } catch (error) {
      if (mounted && !_finished) {
        final failure = describeMediaError(
          error,
          video: entry.kind == CallDeviceKind.camera,
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(failure.message)),
        );
      }
    }
  }

  Future<void> _replaceLocalTrack(MediaStreamTrack track) async {
    final pc = _peerConnection;
    if (pc == null) return;
    MediaStreamTrack? previous;
    for (final sender in await pc.getSenders()) {
      final current = sender.track;
      if (current != null && current.kind == track.kind) {
        previous = current;
        await sender.replaceTrack(track);
      }
    }
    final oldStream = _localRenderer.srcObject;
    final tracks = <MediaStreamTrack>[];
    if (oldStream != null) {
      for (final existing in oldStream.getTracks()) {
        if (existing.kind != track.kind) tracks.add(existing);
      }
    }
    tracks.add(track);
    final replacement = await createLocalMediaStream(
      'local-${DateTime.now().microsecondsSinceEpoch}',
    );
    for (final item in tracks) {
      await replacement.addTrack(item);
    }
    if (mounted && !_finished) {
      setState(() {
        _localStream = replacement;
        _localRenderer.srcObject = replacement;
        if (track.kind == 'video') _videoTrack = track;
      });
    }
    await previous?.stop();
  }

  /// Opens capture with a typed failure. On desktop browsers without a camera
  /// we keep audio instead of dropping the entire call.
  Future<MediaStream> _openLocalMedia() async {
    final settings = _callSettings ?? await CallSettings.load();
    _callSettings = settings;
    try {
      return await navigator.mediaDevices.getUserMedia({
        'audio': {
          'noiseSuppression': settings.noiseSuppression,
        },
        'video': widget.video
            ? {
                'facingMode': 'user',
                if (settings.backgroundBlur) 'backgroundBlur': true,
              }
            : false,
      });
    } catch (error) {
      final failure = describeMediaError(error, video: widget.video);
      if (!widget.video ||
          (failure.kind != CallMediaFailureKind.deviceNotFound &&
              failure.kind != CallMediaFailureKind.deviceBusy)) {
        throw failure;
      }
      try {
        final audioOnly = await navigator.mediaDevices.getUserMedia({
          'audio': {
            'noiseSuppression': settings.noiseSuppression,
          },
          'video': false,
        });
        if (mounted && !_finished) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
              content: Text('Camera unavailable. Continuing with audio only.'),
            ),
          );
        }
        _videoUnavailable = true;
        _diagnostic('audio_only_fallback');
        return audioOnly;
      } catch (_) {
        throw failure;
      }
    }
  }

  Future<void> _refresh() async {
    if (_polling || _finished) return;
    _polling = true;
    try {
      final heartbeatDue = _lastHeartbeat == null ||
          DateTime.now().difference(_lastHeartbeat!) >=
              const Duration(seconds: 20);
      final action = _everConnected && !_serverConnectedReported
          ? 'connected'
          : _status == 'Connected' && heartbeatDue
              ? 'heartbeat'
              : 'refresh';
      if (!widget.outgoing &&
          !_receivedOffer &&
          _serverStatus == CallStatus.accepted) {
        unawaited(_send('ready', {}).catchError((Object _) {}));
      }
      final record = await Calls.advance(widget.callId, action);
      if (_finished) return;
      if (action != 'refresh' && record.status == CallStatus.connected) {
        _serverConnectedReported = true;
        _lastHeartbeat = DateTime.now();
      }
      _applyRecord(record);
    } catch (_) {
      // A media connection can survive an unavailable signaling service.
      _diagnostic('status_unavailable');
    } finally {
      _polling = false;
    }
  }

  void _applyRecord(CallRecord record) {
    final previous = _serverStatus;
    _serverStatus = record.status;
    if (record.status.terminal) {
      unawaited(
        _finish(
          error: record.status == CallStatus.completed
              ? null
              : record.outcome(_myId),
        ),
      );
      return;
    }
    if (record.status == CallStatus.accepted) {
      // The callee repeats `ready` over Realtime, but that broadcast can be
      // lost during subscribe/reconnect. The call row is authoritative, so
      // the caller also starts negotiation when its status poll sees accept.
      unawaited(
        _offerInitial().catchError((Object _) {
          if (!_finished) {
            unawaited(
              _finish(action: 'fail', error: 'Call signaling failed.'),
            );
          }
        }),
      );
    }
    if (previous == record.status) return;
    if (record.status == CallStatus.ringing) {
      _transition(CallPhase.ringing);
      unawaited(_feedback.play(CallFeedbackCue.ringback));
      _setStatus('Calling ${widget.peer.label}…');
      // Server timestamp is authoritative; this is an independent UI ceiling.
      _armDeadline(const Duration(seconds: 52), 'No answer.');
    } else if (record.status == CallStatus.accepted && !_everConnected) {
      _transition(CallPhase.accepted);
      unawaited(_feedback.stop());
      _setStatus('Connecting…');
      _armDeadline(const Duration(seconds: 35), 'Could not connect the call.');
    }
  }

  Future<void> _offer({bool restart = false}) async {
    final pc = _peerConnection;
    if (pc == null || _finished || (_offerPending && !restart)) return;
    _offerPending = true;
    _remoteDescriptionPending = true;
    if (restart) _pendingCandidates.clear();
    if (restart) await pc.restartIce();
    final offer = restart
        ? await pc.createOffer({'iceRestart': true})
        : await pc.createOffer();
    if (_finished) return;
    await pc.setLocalDescription(offer);
    _diagnostic('offer_created');
    await _send('offer', {'sdp': offer.sdp, 'type': offer.type});
    _diagnostic('offer_sent');
  }

  Future<void> _offerInitial() async {
    if (!widget.outgoing ||
        !_signalingReady ||
        _offeredInitially ||
        _finished) {
      return;
    }
    _offeredInitially = true;
    _diagnostic('offer_initial');
    await _offer();
  }

  Future<void> _onSignal(Map<String, dynamic> payload) async {
    final pc = _peerConnection;
    if (_finished ||
        pc == null ||
        payload['to'] != _myId ||
        payload['from'] != _peerId) {
      return;
    }
    final raw = payload['data'];
    if (raw is! Map) return;
    final kind = payload['kind'];
    if (kind == 'ready' &&
        widget.outgoing &&
        _signalingReady &&
        !_offeredInitially) {
      _diagnostic('received_ready');
      await _offerInitial();
      return;
    }
    if (kind == 'offer' && !widget.outgoing ||
        kind == 'answer' && widget.outgoing && _offerPending) {
      final sdp = raw['sdp'];
      if (sdp is! String || raw['type'] != kind) return;
      if (kind == 'offer') {
        _diagnostic('offer_received');
        _receivedOffer = true;
      } else {
        _diagnostic('answer_received');
      }
      await pc.setRemoteDescription(RTCSessionDescription(sdp, kind as String));
      _remoteDescriptionPending = false;
      _diagnostic('remote_description_set_$kind');
      _resumeRemotePlayback();
      for (final candidate in _pendingCandidates) {
        await _release(() => pc.addCandidate(candidate));
      }
      _pendingCandidates.clear();
      if (kind == 'offer') {
        final answer = await pc.createAnswer();
        if (_finished) return;
        await pc.setLocalDescription(answer);
        _diagnostic('answer_created');
        await _send('answer', {'sdp': answer.sdp, 'type': answer.type});
        _diagnostic('answer_sent');
      } else {
        _offerPending = false;
      }
    } else if (kind == 'ice') {
      final candidate = raw['candidate'];
      final mid = raw['sdpMid'];
      final index = raw['sdpMLineIndex'];
      if (candidate is! String ||
          (mid != null && mid is! String) ||
          (index != null && index is! int)) {
        return;
      }
      final ice = RTCIceCandidate(candidate, mid as String?, index as int?);
      if (_remoteDescriptionPending) {
        if (_pendingCandidates.length < 128) _pendingCandidates.add(ice);
      } else {
        await _release(() => pc.addCandidate(ice));
      }
    } else if (kind == 'restart' && widget.outgoing && _everConnected) {
      _beginRecovery();
    } else if (kind == 'chat') {
      // Handle in-call chat messages
      _handleCallChatSignal(Map<String, dynamic>.from(raw));
    }
  }

  Future<void> _checkNetworkChange() async {
    try {
      final state = await _peerConnection?.getConnectionState();
      if (state != RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _beginRecovery();
      }
    } catch (_) {}
  }

  void _beginRecovery() {
    if (_finished || !_everConnected || _recovery != null) return;
    if (!_machine.shouldRetryReconnect) {
      unawaited(_finish(
        action: 'fail',
        error: 'Connection lost. Please try again.',
      ));
      return;
    }
    _transition(CallPhase.reconnecting);
    if (_finished) return;
    _setStatus('Reconnecting…');
    _recoverArms = 0;
    _recovery = Timer(const Duration(seconds: 3), () => unawaited(_recover()));
  }

  Future<void> _recover() async {
    if (_finished || _status == 'Connected') return;
    if (!_machine.shouldRetryReconnect) {
      await _finish(
        action: 'fail',
        error: 'Connection lost. Please try again.',
      );
      return;
    }
    // Bound the 8s re-arm loop so a single disconnect episode cannot retry
    // indefinitely (CodeRabbit). Reset on each new `_beginRecovery`.
    if (_recoverArms >= _machine.maxReconnectAttempts) {
      await _finish(
        action: 'fail',
        error: 'Connection lost. Please try again.',
      );
      return;
    }
    _recoverArms++;
    _diagnostic('reconnect_attempt_$_restarts');
    try {
      if (widget.outgoing) {
        if (_offerPending) {
          await _peerConnection?.setLocalDescription(
            RTCSessionDescription('', 'rollback'),
          );
          _offerPending = false;
        }
        await _offer(restart: true);
      } else {
        _remoteDescriptionPending = true;
        await _send('restart', {});
      }
    } catch (_) {
      _diagnostic('restart_unavailable');
    }
    if (!_finished && _status != 'Connected') {
      _recovery = Timer(
        const Duration(seconds: 8),
        () => unawaited(_recover()),
      );
    }
  }

  Future<void> _send(String kind, Map<String, dynamic> data) async {
    if (_finished || Supa.currentUser?.id != _myId) return;
    await _client.rpc(
      'signal_bro_call',
      params: {'p_id': widget.callId, 'p_kind': kind, 'p_data': data},
    ).timeout(Calls.timeout);
  }

  Future<void> _advanceQuietly(String action) async {
    if (Supa.currentUser?.id != _myId) return;
    try {
      if (action == 'end' && _everConnected && !_serverConnectedReported) {
        // A fast hangup can race the first connected report. Preserve the
        // completed outcome before finalizing, even for a sub-second call.
        try {
          await Calls.advance(widget.callId, 'connected');
        } catch (_) {}
      }
      if (Supa.currentUser?.id == _myId) {
        final status = await CallSessionReconcile.applyTerminal(
          callId: widget.callId,
          actorId: _myId,
          action: action,
          onDiagnostic: _diagnostic,
        );
        // If the terminal write is deferred (offline/timeout/JWT), queue it so
        // the lifecycle reconciler retries once the device is online. This
        // prevents a lost `end` leaving a phantom active call and blocking the
        // peer's next call for up to a minute.
        if (status == CallReconcileStatus.deferred) {
          CallLifecycleSync.scheduleTerminal(
            callId: widget.callId,
            actorId: _myId,
            action: action,
          );
        } else if (status == CallReconcileStatus.alreadyTerminal) {
          _diagnostic('already_terminal_$action');
        }
      }
    } catch (_) {}
  }

  void _setStatus(String value) {
    if (mounted && !_finished) setState(() => _status = value);
  }

  Future<void> _reportCandidateType(RTCPeerConnection pc) async {
    try {
      final reports = await pc.getStats().timeout(const Duration(seconds: 3));
      if (_finished) return;
      final selected = <Object?>{};
      for (final report in reports) {
        if (report.type == 'transport') {
          selected.add(report.values['selectedCandidatePairId']);
        }
      }
      for (final pair
          in reports.where((report) => report.type == 'candidate-pair')) {
        if (!selected.contains(pair.id) &&
            !(pair.values['nominated'] == true &&
                pair.values['state'] == 'succeeded')) {
          continue;
        }
        for (final local in reports
            .where((report) => report.id == pair.values['localCandidateId'])) {
          final type = local.values['candidateType'];
          if (const {'host', 'srflx', 'prflx', 'relay'}.contains(type)) {
            _diagnostic('candidate_$type');
          }
        }
      }
    } catch (_) {/* Unsupported or closing connections do not expose stats. */}
  }

  void _diagnostic(String category) {
    // Structured, non-sensitive logging for debugging WebRTC issues.
    // Never logs SDP, credentials, tokens, or private user data.
    if (kDebugMode) {
      debugPrint('RTC: $category');
    }
    // In production, could forward to a telemetry endpoint here.
  }

  Future<void> _switchCamera() async {
    final old = _videoTrack;
    if (_finished || _switching || !_canSwitch || old == null) return;
    setState(() => _switching = true);
    final operation = _replaceCamera(old);
    _cameraOperation = operation;
    try {
      await operation;
    } catch (error) {
      if (mounted && !_finished) {
        final failure = describeMediaError(error, video: true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(failure.message)),
        );
      }
    } finally {
      _cameraOperation = null;
      if (mounted && !_finished) setState(() => _switching = false);
    }
  }

  Future<void> _replaceCamera(MediaStreamTrack old) async {
    final cameras = await Helper.cameras;
    if (_finished || cameras.length < 2) return;
    if (!kIsWeb) {
      // Native flutter_webrtc swaps capture hardware on the same sender track.
      final switched = await Helper.switchCamera(old);
      if (switched) {
        // switchCamera reports success, not the camera's facing direction.
        // Toggle the facing state so the local preview mirror follows hardware.
        _front = !_front;
      }
      return;
    }
    final sender = _videoSender;
    if (sender == null) return;
    final activeId = old.getSettings()['deviceId'];
    final facing = _front ? 'environment' : 'user';
    MediaStream? stream;
    try {
      stream = await navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {
          'facingMode': {'exact': facing},
        },
      });
    } catch (_) {
      if (_finished) return;
      // Desktops often have no facing-mode metadata. Cycle actual device IDs.
      final index = cameras.indexWhere(
        (camera) => camera.deviceId == activeId,
      );
      final next = cameras[(index + 1) % cameras.length];
      try {
        stream = await navigator.mediaDevices.getUserMedia({
          'audio': false,
          'video': {
            'deviceId': {'exact': next.deviceId},
          },
        });
      } catch (_) {
        if (_finished) return;
        rethrow;
      }
    }
    // If call ended while acquiring stream, release it immediately.
    if (_finished) {
      await _releaseStream(stream);
      return;
    }
    var installed = false;
    try {
      if (_finished) return;
      final next = stream.getVideoTracks().single;
      if (activeId != null && next.getSettings()['deviceId'] == activeId) {
        throw StateError('Camera did not change');
      }
      next.enabled = !_cameraOff;
      await sender.replaceTrack(next);
      final previous = _cameraStream;
      _cameraStream = stream;
      _videoTrack = next;
      next.enabled = !_cameraOff;
      installed = true;
      _front = next.getSettings()['facingMode'] == 'user';
      if (!_finished) _localRenderer.srcObject = stream;
      if (previous != null) {
        await _releaseStream(previous);
      } else {
        await _release(old.stop);
        await _release(() async {
          await _localStream?.removeTrack(old);
        });
      }
    } finally {
      if (!installed) await _releaseStream(stream);
    }
  }

  static Future<void> _release(Future<void> Function() close) async {
    try {
      await close();
    } catch (_) {}
  }

  static Future<void> _releaseStream(MediaStream stream) async {
    for (final track in stream.getTracks()) {
      await _release(track.stop);
    }
    await _release(stream.dispose);
  }

  Future<void> _finish({
    String? action,
    String? error,
    bool navigate = true,
  }) async {
    if (_finished || _finishing) return;
    _finishing = true;
    _transition(
      action == 'fail' ? CallPhase.failed : CallPhase.ended,
      reason: _machine.reasonFor(error),
    );
    if (action == 'fail') {
      unawaited(_feedback.play(CallFeedbackCue.denied));
    } else if (action == 'end') {
      unawaited(_feedback.play(CallFeedbackCue.hangup));
    }
    _clock.stop();
    if (_everConnected) {
      _diagnostic('connected_seconds_${_clock.elapsed.inSeconds}');
    }
    _deadline?.cancel();
    _poll?.cancel();
    _ticker?.cancel();
    _recovery?.cancel();
    unawaited(
      _release(() async {
        await _network?.cancel();
      }),
    );
    unawaited(
      _release(() async {
        await _auth?.cancel();
      }),
    );
    if (action != null && (_sessionCreated || widget.outgoing)) {
      // Do not make media/resource cleanup depend on an online database.
      unawaited(_advanceQuietly(action));
    }
    final channel = _channel;
    if (channel != null) {
      unawaited(
        _release(() async {
          await _client.removeChannel(channel);
        }),
      );
    }
    final pc = _peerConnection;
    if (pc != null) {
      unawaited(
        _release(() async {
          await pc.close();
          await pc.dispose();
        }),
      );
    }
    final local = _localStream;
    if (local != null) unawaited(_releaseStream(local));
    unawaited(
      _release(() async {
        await _release(() async {
          await _cameraOperation;
        });
        final camera = _cameraStream;
        if (camera != null) await _releaseStream(camera);
      }),
    );
    unawaited(
      _release(() async {
        await _release(() async {
          await _rendererSetup;
        });
        await _release(_localRenderer.dispose);
        await _release(_remoteRenderer.dispose);
      }),
    );
    if (!mounted || !navigate) return;
    if (error != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
    final route = ModalRoute.of(context);
    if (route?.isCurrent == true) {
      if (Navigator.of(context).canPop()) Navigator.of(context).pop();
    } else if (route?.isActive == true) {
      route!.navigator?.removeRoute(route);
    }
  }

  /// Decline an incoming call with an optional quick reply message.
  Future<void> _declineWithReply(QuickDeclineReply? reply) async {
    if (_finished) return;
    setState(() => _showingQuickReplies = false);
    try {
      await Calls.advance(widget.callId, 'reject');
      if (reply != null && mounted && !_finished) {
        // Send the quick reply as a message in the conversation
        await _sendQuickReplyMessage(reply.template);
      }
    } catch (e) {
      debugPrint('Decline failed: $e');
    }
    await _finish(action: 'end');
  }

  /// Send a quick reply message to the conversation.
  Future<void> _sendQuickReplyMessage(String text) async {
    try {
      await Supa.sendMessage(widget.conversationId, text);
    } catch (e) {
      debugPrint('Quick reply send failed: $e');
    }
  }

  /// Send a transient reaction during an active call.
  Future<void> _sendReaction(CallReaction reaction) async {
    if (!_everConnected || _finished || _channel == null) return;
    try {
      final payload = <String, dynamic>{
        'type': 'reaction',
        'reaction': reaction.emoji,
        'from': Supa.currentUser!.id,
      };
      try {
        await _channel!.sendBroadcastMessage(event: 'signal', payload: payload);
      } catch (_) {
        await _channel!.httpSend(event: 'signal', payload: payload);
      }
    } catch (e) {
      debugPrint('Send reaction failed: $e');
    }
    if (mounted) setState(() => _showingReactions = false);
  }

  /// Handle incoming call chat signal.
  void _handleCallChatSignal(Map<String, dynamic> data) {
    if (data['type'] != 'chat') return;
    final msg = CallChatMessage(
      senderId: data['from'] as String,
      content: data['message'] as String,
      timestamp: DateTime.now(),
    );
    if (mounted) {
      setState(() => _callChatMessages.add(msg));
      // Scroll to bottom
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_callChatScrollController.hasClients) {
          _callChatScrollController.animateTo(
            _callChatScrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  /// Toggle reactions panel during active calls.
  void _toggleReactions() {
    if (!_everConnected || _finished) return;
    setState(() => _showingReactions = !_showingReactions);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    CallSessionLifecycle.instance.release(widget.callId);
    unawaited(_finish(action: 'end', navigate: false));
    // Let the hangup cue finish before tearing the player down.
    _feedbackDisposeTimer?.cancel();
    _feedbackDisposeTimer = Timer(const Duration(milliseconds: 1200), () {
      if (!_feedbackDisposed) {
        _feedbackDisposed = true;
        unawaited(_feedback.dispose());
      }
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = reduceMotionOf(context);
    // Entrance: outgoing slides in horizontally, incoming scales from 0.9.
    return LayoutBuilder(builder: (context, box) {
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.0, end: 1.0),
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) {
          if (reduceMotion) return child!;
          final scale = 0.9 + 0.1 * t;
          final dx = widget.outgoing ? (1 - t) * 0.12 : 0.0;
          return Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(dx, 0),
              child: Transform.scale(scale: scale, child: child),
            ),
          );
        },
        child: Scaffold(
          backgroundColor: const Color(0xFF121318),
          body: SafeArea(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  top: 16,
                  left: 0,
                  right: 0,
                  child: Center(child: _buildStatusPill()),
                ),
                if (_status != 'Connected' && !_turnAvailable && !_finished)
                  Positioned(
                    top: 64,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Semantics(
                        label:
                            'Relay unavailable. Calls may fail on restricted networks.',
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 24),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0x66B45309),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0x66F59E0B)),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.warning_amber_rounded,
                                  size: 14, color: Color(0xFFFFB74D)),
                              SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Relay unavailable · calls may fail on restricted networks',
                                  style: TextStyle(
                                    color: Color(0xFFFFE0B2),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_videoActive &&
                    _remoteRenderer.srcObject != null &&
                    !_remoteCameraOff)
                  RTCVideoView(
                    _remoteRenderer,
                    objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                  )
                else if (_videoActive &&
                    _remoteRenderer.srcObject != null &&
                    _remoteCameraOff)
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 96,
                          height: 96,
                          decoration: BoxDecoration(
                            color: const Color(0xFF292A2F),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white12),
                          ),
                          child: Icon(
                            Icons.videocam_off_outlined,
                            size: 42,
                            color: Colors.white54,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          '${widget.peer.label} turned off their camera',
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 15),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'You can keep talking',
                          style: TextStyle(color: Colors.white38, fontSize: 13),
                        ),
                      ],
                    ),
                  )
                else
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Avatar(
                          name: widget.peer.peerInitial,
                          url: widget.peer.avatarUrl,
                          digitalConfig: widget.peer.avatarConfig,
                          size: 116,
                        ),
                        const SizedBox(height: 20),
                        Text(
                          widget.peer.label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '@${widget.peer.username}',
                          style: const TextStyle(color: Colors.white70),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                if (_videoActive && _signalingReady) _buildLocalPip(box),
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 16,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xF01C1E24),
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(color: Colors.white12),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.42),
                              blurRadius: 28,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _CallControl(
                                      label: _muted
                                          ? 'Unmute microphone'
                                          : 'Mute microphone',
                                      caption: _muted ? 'Unmute' : 'Mute',
                                      icon: _muted ? Icons.mic_off : Icons.mic,
                                      color: _muted
                                          ? Colors.red.withValues(alpha: 0.8)
                                          : const Color(0xFF292A2F),
                                      onTap: () {
                                        setState(() => _muted = !_muted);
                                        _feedback.setEnabled(!_muted);
                                        for (final track
                                            in _localStream?.getAudioTracks() ??
                                                <MediaStreamTrack>[]) {
                                          track.enabled = !_muted;
                                        }
                                      },
                                    ),
                                    if (_videoActive) ...[
                                      _CallControl(
                                        label: _cameraOff
                                            ? 'Turn camera on'
                                            : 'Turn camera off',
                                        caption:
                                            _cameraOff ? 'Camera on' : 'Camera',
                                        icon: _cameraOff
                                            ? Icons.videocam_off
                                            : Icons.videocam,
                                        color: _cameraOff
                                            ? Colors.red.withValues(alpha: 0.8)
                                            : const Color(0xFF292A2F),
                                        onTap: () {
                                          setState(
                                              () => _cameraOff = !_cameraOff);
                                          _videoTrack?.enabled = !_cameraOff;
                                        },
                                      ),
                                      _CallControl(
                                        label: 'Switch camera',
                                        caption: 'Flip',
                                        icon: Icons.flip_camera_ios_outlined,
                                        busy: _switching,
                                        onTap: _canSwitch && !_switching
                                            ? _switchCamera
                                            : null,
                                      ),
                                    ],
                                    if (!kIsWeb &&
                                        (defaultTargetPlatform ==
                                                TargetPlatform.android ||
                                            defaultTargetPlatform ==
                                                TargetPlatform.iOS))
                                      _CallControl(
                                        label: _speaker
                                            ? 'Use earpiece'
                                            : 'Use speaker',
                                        caption:
                                            _speaker ? 'Earpiece' : 'Speaker',
                                        icon: _speaker
                                            ? Icons.volume_up
                                            : Icons.hearing,
                                        onTap: !_signalingReady
                                            ? null
                                            : () async {
                                                try {
                                                  final next = !_speaker;
                                                  if (next) {
                                                    await Helper
                                                        .setSpeakerphoneOnButPreferBluetooth();
                                                  } else {
                                                    await Helper
                                                        .setSpeakerphoneOn(
                                                            false);
                                                  }
                                                  if (mounted && !_finished) {
                                                    setState(
                                                        () => _speaker = next);
                                                  }
                                                } catch (_) {}
                                              },
                                      ),
                                    _CallControl(
                                      label: 'Select call devices',
                                      caption: 'Devices',
                                      icon: Icons.devices_other_rounded,
                                      onTap: !_signalingReady || _finished
                                          ? null
                                          : _openDevicePicker,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            if (_everConnected)
                              _CallControl(
                                label: 'Reactions',
                                caption: 'React',
                                icon: Icons.emoji_emotions_outlined,
                                onTap: _toggleReactions,
                              ),
                            const SizedBox(width: 10),
                            _CallControl(
                              label: 'End call',
                              caption: 'End',
                              icon: Icons.call_end,
                              color: Colors.redAccent,
                              onTap: () => _finish(action: 'end'),
                              prominent: true,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                _buildQuickRepliesOverlay(),
                _buildReactionsOverlay(),
              ],
            ),
          ),
        ),
      );
    });
  }

  /// Build quick replies overlay for incoming calls.
  Widget _buildQuickRepliesOverlay() {
    if (!_showingQuickReplies) return const SizedBox.shrink();
    return Positioned(
      left: 16,
      right: 16,
      bottom: 120,
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xF01C1E24),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.4),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Decline with message',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: QuickDeclineReply.values.map((reply) {
                  return InkWell(
                    onTap: () => _declineWithReply(reply),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF292A2F),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Text(
                        reply.template,
                        style:
                            const TextStyle(color: Colors.white, fontSize: 13),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => _declineWithReply(null),
                child: const Text(
                  'Decline without message',
                  style: TextStyle(
                    color: app_colors.P.error,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Build reactions overlay for active calls.
  Widget _buildReactionsOverlay() {
    if (!_showingReactions) return const SizedBox.shrink();
    return Positioned(
      left: 16,
      right: 16,
      bottom: 120,
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xF01C1E24),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.4),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: CallReaction.values.map((reaction) {
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: InkWell(
                  onTap: () => _sendReaction(reaction),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF292A2F),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Text(
                      reaction.emoji,
                      style: const TextStyle(fontSize: 24),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  Offset _pipBaseOffset(BoxConstraints box, Size size) {
    const insetX = 18.0;
    const insetTop = 76.0;
    const insetBottom = 156.0;
    switch (_pipCorner) {
      case _PipCorner.topLeft:
        return const Offset(insetX, insetTop);
      case _PipCorner.topRight:
        return Offset(box.maxWidth - size.width - insetX, insetTop);
      case _PipCorner.bottomLeft:
        return Offset(insetX, box.maxHeight - size.height - insetBottom);
      case _PipCorner.bottomRight:
        return Offset(
          box.maxWidth - size.width - insetX,
          box.maxHeight - size.height - insetBottom,
        );
    }
  }

  Widget _buildLocalPip(BoxConstraints box) {
    final landscape = box.maxWidth > box.maxHeight;
    final size = landscape ? const Size(160, 100) : const Size(100, 144);
    final base = _pipBaseOffset(box, size);
    final offset = _pipDragOffset ?? base;
    final left = offset.dx.clamp(
      0.0,
      (box.maxWidth - size.width).clamp(0.0, 1e9),
    );
    final top = offset.dy.clamp(
      0.0,
      (box.maxHeight - size.height).clamp(0.0, 1e9),
    );
    return AnimatedPositioned(
      duration: _pipDragOffset == null
          ? const Duration(milliseconds: 220)
          : Duration.zero,
      curve: Curves.easeOut,
      left: left,
      top: top,
      width: size.width,
      height: size.height,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) => setState(() => _pipDragOffset = base),
        onPanUpdate: (details) {
          setState(() {
            _pipDragOffset = (_pipDragOffset ?? base) + details.delta;
          });
        },
        onPanEnd: (_) {
          final center = (_pipDragOffset ?? base) +
              Offset(size.width / 2, size.height / 2);
          final isLeft = center.dx < box.maxWidth / 2;
          final isTop = center.dy < box.maxHeight / 2;
          setState(() {
            _pipCorner = isTop
                ? (isLeft ? _PipCorner.topLeft : _PipCorner.topRight)
                : (isLeft ? _PipCorner.bottomLeft : _PipCorner.bottomRight);
            _pipDragOffset = null;
          });
        },
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: RTCVideoView(
                  _localRenderer,
                  mirror: _front,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                ),
              ),
              const Positioned(
                right: 6,
                top: 6,
                child: Icon(Icons.open_with, size: 14, color: Colors.white70),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusPill() {
    final label = _everConnected
        ? '$_status · ${CallRecord.formatDuration(_clock.elapsed)}'
        : _status;
    final shown = _remoteCameraOff ? '$label · Camera off' : label;
    return Semantics(
      label: shown,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xE61E1F25),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: reduceMotionOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: _statusColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            AnimatedSwitcher(
              duration: reduceMotionOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(
                  scale: animation.drive(
                    Tween<double>(begin: 0.96, end: 1),
                  ),
                  child: child,
                ),
              ),
              child: Text(
                shown,
                key: ValueKey('$_status-$_remoteCameraOff'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CallControl extends StatelessWidget {
  const _CallControl({
    required this.label,
    required this.icon,
    required this.onTap,
    this.caption,
    this.busy = false,
    this.color = const Color(0xFF292A2F),
    this.prominent = false,
  });
  final String label;
  final String? caption;
  final IconData icon;
  final VoidCallback? onTap;
  final bool busy;
  final Color color;
  final bool prominent;
  @override
  Widget build(BuildContext context) {
    final size = prominent ? 54.0 : 48.0;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      child: SizedBox(
        width: 66,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Tooltip(
              message: label,
              child: AnimatedContainer(
                duration: reduceMotionOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 150),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(prominent ? 27 : 18),
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(prominent ? 27 : 18),
                  child: InkWell(
                    onTap: onTap,
                    borderRadius: BorderRadius.circular(prominent ? 27 : 18),
                    child: SizedBox.square(
                      dimension: size,
                      child: Center(
                        child: AnimatedSwitcher(
                          duration: reduceMotionOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 140),
                          transitionBuilder: (child, animation) =>
                              ScaleTransition(
                            scale: animation.drive(
                              Tween<double>(begin: 0.82, end: 1),
                            ),
                            child: FadeTransition(
                              opacity: animation,
                              child: child,
                            ),
                          ),
                          child: busy
                              ? const SizedBox.square(
                                  key: ValueKey('busy'),
                                  dimension: 19,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  icon,
                                  key: ValueKey(icon),
                                  size: prominent ? 25 : 22,
                                  color: onTap == null
                                      ? Colors.white38
                                      : Colors.white,
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              caption ?? label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: onTap == null ? Colors.white38 : Colors.white70,
                fontSize: 10,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
