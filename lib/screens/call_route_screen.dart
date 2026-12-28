import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../models/call_record.dart';
import '../models/profile.dart';
import '../services/call_route.dart';
import '../services/calls.dart';
import '../services/supabase.dart';
import '../ui/states.dart';
import 'call_screen.dart';
import 'livekit_call_screen.dart';

/// Resolves the profile and authoritative call state needed by either call
/// implementation. The in-memory extra is only an optimization for normal
/// push navigation; it is not required for refresh or deep links.
class CallRouteScreen extends StatefulWidget {
  const CallRouteScreen({
    super.key,
    required this.conversationId,
    required this.callId,
    required this.autoAccept,
    this.initialPeer,
    this.outgoing = false,
    this.video = false,
  });

  final String conversationId;
  final String callId;
  final bool autoAccept;
  final Profile? initialPeer;
  final bool outgoing;
  final bool video;

  @override
  State<CallRouteScreen> createState() => _CallRouteScreenState();
}

class _CallRouteScreenState extends State<CallRouteScreen> {
  bool _loading = true;
  String? _error;
  CallRouteTarget? _target;
  Profile? _peer;
  Profile? _directPeer;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_resolve());
  }

  Future<void> _resolve() async {
    final generation = ++_generation;
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
      _directPeer = null;
      _target = null;
      _peer = null;
    });
    try {
      final record = await Calls.get(widget.callId);
      // A newly initiated outgoing call has no row yet. Only use the cached
      // profile for that case; an existing row must be restored, never started
      // a second time merely because navigation supplied a Profile extra.
      final initialPeer = widget.initialPeer;
      if (shouldStartNewOutgoingCall(
        record: record,
        outgoing: widget.outgoing,
        hasInitialPeer: initialPeer != null,
      )) {
        if (generation != _generation) return;
        setState(() {
          _directPeer = initialPeer;
          _loading = false;
        });
        return;
      }
      final target = resolveCallRoute(
        record,
        Supa.currentUser?.id,
        widget.conversationId,
        allowActive: const bool.fromEnvironment('USE_LIVEKIT'),
      );
      if (!mounted || generation != _generation) return;
      if (target == null) {
        _goToRecentCalls();
        return;
      }
      final peer = widget.initialPeer?.id == target.peerId
          ? widget.initialPeer
          : await Supa.getProfile(target.peerId);
      if (!mounted || generation != _generation) return;
      if (peer == null) {
        _goToRecentCalls();
        return;
      }
      setState(() {
        _target = target;
        _peer = peer;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _error = 'The call could not be restored. Check your connection.';
      });
    }
  }

  @override
  void didUpdateWidget(covariant CallRouteScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversationId == widget.conversationId &&
        oldWidget.callId == widget.callId &&
        oldWidget.autoAccept == widget.autoAccept &&
        oldWidget.outgoing == widget.outgoing &&
        oldWidget.video == widget.video &&
        oldWidget.initialPeer?.id == widget.initialPeer?.id) {
      return;
    }
    unawaited(_resolve());
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  void _goToRecentCalls() {
    if (!mounted) return;
    final generation = _generation;
    final callId = widget.callId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && generation == _generation) {
        context.go('/recent-calls?id=$callId');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_directPeer case final directPeer?) {
      return _callScreen(
        directPeer,
        outgoing: true,
        video: widget.video,
        callId: widget.callId,
      );
    }
    final target = _target;
    final peer = _peer;
    if (_loading) {
      return const Scaffold(body: Center(child: BroSpinner()));
    }
    if (target == null || peer == null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error ?? 'This call is no longer available.'),
              const SizedBox(height: 12),
              if (_error != null)
                TextButton(onPressed: () => unawaited(_resolve()), child: const Text('Retry')),
              TextButton(
                onPressed: () => context.go('/recent-calls?id=${widget.callId}'),
                child: const Text('Back to calls'),
              ),
            ],
          ),
        ),
      );
    }
    return _callScreen(
      peer,
      outgoing: target.outgoing,
      video: target.record.video,
      callId: target.record.id,
      initialRecord: target.record,
    );
  }

  Widget _callScreen(
    Profile peer, {
    required bool outgoing,
    required bool video,
    required String callId,
    CallRecord? initialRecord,
  }) {
    if (const bool.fromEnvironment('USE_LIVEKIT')) {
      return LiveKitCallScreen(
        conversationId: widget.conversationId,
        peer: peer,
        callId: callId,
        video: video,
        outgoing: outgoing,
        autoAccept: widget.autoAccept,
        initialRecord: initialRecord,
      );
    }
    return CallScreen(
      conversationId: widget.conversationId,
      peer: peer,
      callId: callId,
      video: video,
      outgoing: outgoing,
      initialRecord: initialRecord,
    );
  }
}
