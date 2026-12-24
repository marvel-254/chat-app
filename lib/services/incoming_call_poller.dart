import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../services/call_feedback.dart';
import '../services/call_lifecycle.dart';
import '../services/call_session_reconcile.dart';
import '../models/call_record.dart';
import '../services/calls.dart';
import '../services/connection_monitor.dart';
import '../services/supabase.dart';
import '../widgets/cached_image.dart';

/// Handles periodic polling for incoming calls as a fallback when push
/// notifications are unavailable or delayed. This is a focused navigation seam
/// so [main.dart] stays minimal — it only calls [IncomingCallPoller.start].
class IncomingCallPoller {
  IncomingCallPoller._();

  static Timer? _timer;
  static Timer? _ringTimer;
  static final CallFeedback _feedback = CallFeedback();
  static DialogRoute<bool>? _incomingDialog;
  static bool _appLocked = false;
  static bool _foreground = true;
  static CallRecord? _promptedCall;
  static bool _checkingIncoming = false;
  static GlobalKey<NavigatorState>? _navigatorKey;
  static GoRouter? _router;

  /// Starts the periodic incoming call poller.
  /// Should be called once during app initialization.
  static void start({
    required GlobalKey<NavigatorState> navigatorKey,
    required GoRouter router,
  }) {
    _navigatorKey = navigatorKey;
    _router = router;

    _timer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => unawaited(_pollIncoming()),
    );
  }

  /// Stops the poller and cleans up resources.
  static void dispose() {
    _timer?.cancel();
    _timer = null;
    _ringTimer?.cancel();
    _ringTimer = null;
    unawaited(_feedback.dispose());
    _incomingDialog?.navigator?.removeRoute(_incomingDialog!);
    _incomingDialog = null;
  }

  /// Reflects the actual lock state (not the lock preference).
  static void setAppLocked(bool locked) {
    _appLocked = locked;
    if (locked) closeIncoming();
  }

  static void closeIncoming() {
    _ringTimer?.cancel();
    _ringTimer = null;
    unawaited(_feedback.stop());
    final route = _incomingDialog;
    if (route?.isActive == true) route!.navigator?.removeRoute(route);
    final prompted = _promptedCall;
    _incomingDialog = null;
    _promptedCall = null;
    if (prompted != null) {
      CallSessionLifecycle.instance.endPrompt(prompted.id);
    }
  }

  static String get _activeLocation {
    final router = _router;
    if (router == null) return '/';
    final matches = router.routerDelegate.currentConfiguration;
    return matches.isEmpty ? '/' : matches.last.matchedLocation;
  }

  static Future<void> _pollIncoming() async {
    if (!_foreground || _appLocked || _checkingIncoming) return;
    final owner = Supa.currentUser?.id;
    final navigator = _navigatorKey?.currentState;
    final location = _activeLocation;
    if (owner == null ||
        navigator == null ||
        !navigator.mounted ||
        location.startsWith('/call/') ||
        !ConnectionMonitor.isOnline.value) {
      return;
    }
    _checkingIncoming = true;
    try {
      final current = _promptedCall;
      if (current != null) {
        if (!current.expiresAt.isAfter(DateTime.now())) {
          closeIncoming();
        } else {
          final fresh = await Calls.get(current.id);
          if (_promptedCall?.id == current.id &&
              fresh?.status != CallStatus.ringing) {
            closeIncoming();
          }
        }
        return;
      }
      final record = await Calls.incoming(owner);
      if (record == null) return;
      final peer = await Supa.getProfile(
        record.callerId,
      ).timeout(Calls.timeout);
      if (!navigator.mounted ||
          peer == null ||
          Supa.currentUser?.id != owner ||
          !_foreground ||
          _appLocked ||
          !record.expiresAt.isAfter(DateTime.now()) ||
          _activeLocation.startsWith('/call/')) {
        return;
      }
      final router = _router;
      if (router == null) return;

      final dialog = DialogRoute<bool>(
        context: navigator.context,
        barrierDismissible: false,
        builder: (context) => PopScope(
          canPop: false,
          child: Dialog(
            backgroundColor: const Color(0xFF202229),
            insetPadding: const EdgeInsets.symmetric(horizontal: 22),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
              side: const BorderSide(color: Colors.white12),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: const Color(0xFF5965E8).withValues(alpha: 0.18),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        record.video ? Icons.videocam_rounded : Icons.call,
                        color: const Color(0xFF9CA5FF),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      record.video
                          ? 'Incoming video call'
                          : 'Incoming voice call',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 20),
                    CircleAvatar(
                      radius: 44,
                      backgroundColor: const Color(0xFF343640),
                      backgroundImage: peer.avatarUrl == null
                          ? null
                          : cachedImageProvider(peer.avatarUrl!),
                      child: peer.avatarUrl == null
                          ? Text(
                              peer.peerInitial,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 30,
                                fontWeight: FontWeight.w600,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      peer.label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '@${peer.username} is calling you',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 28),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 52,
                            child: OutlinedButton.icon(
                              onPressed: () => Navigator.pop(context, false),
                              icon: const Icon(Icons.call_end_rounded),
                              label: const Text('Decline'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFFF7777),
                                side:
                                    const BorderSide(color: Color(0x66FF7777)),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: SizedBox(
                            height: 52,
                            child: FilledButton.icon(
                              onPressed: () => Navigator.pop(context, true),
                              icon: const Icon(Icons.call_rounded),
                              label: const Text('Answer'),
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF36B875),
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      // Final check before pushing dialog: don't show incoming call over lock screen,
      // and suppress a duplicate prompt for the same call (G11A/G11B).
      if (!_foreground || _appLocked) {
        return;
      }
      if (!CallSessionLifecycle.instance.beginPrompt(record.id)) {
        return;
      }
      _promptedCall = record;
      _incomingDialog = dialog;
      // Foreground incoming calls need an audible cue before the user answers.
      // Browsers may suppress it until the user has interacted with the page.
      unawaited(_feedback.play(CallFeedbackCue.ringtone));
      _ringTimer?.cancel();
      _ringTimer = Timer.periodic(const Duration(seconds: 4), (_) {
        if (_incomingDialog == dialog && _foreground && !_appLocked) {
          unawaited(_feedback.play(CallFeedbackCue.ringtone));
        }
      });
      // Let the timer reconcile remote cancellation while the prompt is open.
      unawaited(
        navigator.push(dialog).then((answer) async {
          if (_incomingDialog != dialog) return;
          _incomingDialog = null;
          _ringTimer?.cancel();
          _ringTimer = null;
          unawaited(_feedback.stop());
          _promptedCall = null;
          CallSessionLifecycle.instance.endPrompt(record.id);
          if (Supa.currentUser?.id != owner ||
              !_foreground ||
              _appLocked ||
              answer == null ||
              !record.expiresAt.isAfter(DateTime.now())) {
            return;
          }
          if (answer) {
            if (!_activeLocation.startsWith('/call/')) {
              unawaited(
                router.push(
                  Calls.route(
                    record.conversationId,
                    record.id,
                    record.video,
                    false,
                    autoAccept: true,
                  ),
                  extra: peer,
                ),
              );
            }
          } else {
            final status = await CallSessionReconcile.applyTerminal(
              callId: record.id,
              actorId: owner,
              action: 'reject',
            );
            if (status == CallReconcileStatus.deferred) {
              CallLifecycleSync.scheduleTerminal(
                callId: record.id,
                actorId: owner,
                action: 'reject',
              );
            }
          }
        }),
      );
    } catch (_) {
      // The next poll reconciles; the server expires calls independently.
    } finally {
      _checkingIncoming = false;
    }
  }

  /// Call when app moves to foreground
  static void onForeground() {
    _foreground = true;
  }

  /// Call when app moves to background
  static void onBackground() {
    _foreground = false;
  }
}
