// Shared follow / unfollow control.
//
// One implementation for follower lists, mutual-connection sheets and any
// other social surface. The authoritative state comes back from the server in
// a single call, so private accounts correctly show "Requested" and concurrent
// taps cannot leave the UI out of sync.

import 'dart:async';

import 'package:flutter/material.dart';

import '../services/social_connections.dart';
import '../services/supabase.dart';
import '../theme/app_colors.dart' as app_colors;
import '../ui/errors.dart';
import '../ui/motion.dart';
import '../ui/states.dart';

typedef FollowSetter = Future<FollowState> Function(String userId, bool follow);

class FollowButton extends StatefulWidget {
  const FollowButton({
    super.key,
    required this.userId,
    this.initialState = FollowState.unknown,
    this.followsYou = false,
    this.onChanged,
    this.setFollow,
    this.compact = false,
    this.loadIfUnknown = true,
  });

  final String userId;
  final FollowState initialState;
  final bool followsYou;
  final void Function(FollowState before, FollowState after)? onChanged;

  /// Injectable for tests; defaults to the server-authoritative RPC.
  final FollowSetter? setFollow;
  final bool compact;

  /// Set false when a parent is batch-loading states, to avoid an N+1 lookup.
  final bool loadIfUnknown;

  @override
  State<FollowButton> createState() => _FollowButtonState();
}

class _FollowButtonState extends State<FollowButton> {
  late FollowState _state;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _state = widget.initialState;
    if (_state == FollowState.unknown && widget.loadIfUnknown) {
      unawaited(_loadState());
    }
  }

  @override
  void didUpdateWidget(FollowButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialState != oldWidget.initialState &&
        widget.initialState != FollowState.unknown &&
        !_busy) {
      _state = widget.initialState;
    }
  }

  Future<void> _loadState() async {
    try {
      final results = await Future.wait([
        Supa.isFollowing(widget.userId),
        Supa.hasPendingFollowRequest(widget.userId),
      ]);
      if (!mounted) return;
      setState(() {
        _state = results[0] == true
            ? FollowState.following
            : (results[1] == true ? FollowState.requested : FollowState.none);
      });
    } catch (_) {
      if (mounted) setState(() => _state = FollowState.none);
    }
  }

  Future<void> _toggle() async {
    if (_busy || _state == FollowState.unknown) return;
    final before = _state;
    final shouldFollow = before == FollowState.none;
    // Optimistic, tactile response; corrected by the server answer below.
    setState(() {
      _busy = true;
      _state = shouldFollow
          ? (widget.followsYou ? FollowState.following : FollowState.requested)
          : FollowState.none;
    });
    try {
      final setter = widget.setFollow ?? SocialConnections.setFollow;
      final result = await setter(widget.userId, shouldFollow);
      if (!mounted) return;
      final resolved = result == FollowState.unknown
          ? (shouldFollow ? FollowState.following : FollowState.none)
          : result;
      setState(() {
        _state = resolved;
        _busy = false;
      });
      widget.onChanged?.call(before, resolved);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _state = before;
        _busy = false;
      });
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text(friendlyErrorMessage(error)),
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_state == FollowState.unknown) {
      return const SizedBox(
        width: 24,
        height: 24,
        child: BroSpinner(size: 18),
      );
    }
    final following = _state.isFollowing;
    final requested = _state.isRequested;
    final label = followButtonLabel(_state, followsYou: widget.followsYou);

    final foreground = following || requested
        ? app_colors.muted
        : app_colors.volt;
    return Semantics(
      button: true,
      label: label,
      child: PressScale(
        onTap: _toggle,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: MotionTokens.micro + 80),
          switchInCurve: MotionTokens.defaultEasing,
          child: DecoratedBox(
            key: ValueKey('$_state-$_busy'),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: following || requested
                    ? app_colors.border
                    : app_colors.volt,
                width: 1.2,
              ),
            ),
            child: Padding(
              padding: widget.compact
                  ? const EdgeInsets.symmetric(horizontal: 10, vertical: 5)
                  : const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: _busy
                  ? const BroSpinner(key: ValueKey('busy'), size: 16)
                  : Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: foreground,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
