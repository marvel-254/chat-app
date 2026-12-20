import 'dart:async';

import '../models/call_record.dart';
import 'call_session_reconcile.dart';
import 'connection_monitor.dart';

/// Owns the state of a single in-call session so that (a) lifecycle pauses,
/// (b) backgrounding and (c) push open-handlers cannot create duplicate
/// prompts/sessions, and (d) a terminal action that failed to reach the server
/// is reconciled once the device is online again.
///
/// Deliberately not a `ChangeNotifier` (call screens are Flutter widgets that
/// can hold their own state); it exposes lifecycle hooks the screens poll.
class CallSessionLifecycle {
  CallSessionLifecycle._();

  static final CallSessionLifecycle _instance = CallSessionLifecycle._();
  static CallSessionLifecycle get instance => _instance;

  /// Actively ringing/present call ids that a UI prompt is allowed to show.
  final Set<String> _prompted = <String>{};

  /// Call ids with a pending terminal action awaiting online reconciliation.
  final Map<String, _PendingAction> _pending = <String, _PendingAction>{};

  Timer? _reconcileTimer;

  /// Called whenever a call row may have moved to a terminal state the local
  /// UI missed. Implementations navigate/show the authoritative outcome.
  void Function(CallRecord record)? onReconciliation;

  void _startReconcile() {
    _reconcileTimer ??= Timer.periodic(const Duration(seconds: 15), (_) {
      unawaited(_reconcileAll());
    });
  }

  void _stopReconcile() {
    _reconcileTimer?.cancel();
    _reconcileTimer = null;
  }

  /// Register a call as being actively prompted (poller or push). Returns true
  /// when the caller should proceed; false if a prompt/session for this call is
  /// already active (duplicate suppression).
  bool beginPrompt(String callId) {
    if (_prompted.contains(callId)) return false;
    _prompted.add(callId);
    return true;
  }

  void endPrompt(String callId) => _prompted.remove(callId);

  /// Called when the app is backgrounded: cancel any transient prompt and stop
  /// ticking; the poller/push decides whether to re-queue an *incoming* prompt
  /// on resume. Terminal actions are retained so reconciliation can run.
  void onBackground() {
    // Keep pending actions; they reconcile on resume.
    _prompted.clear();
  }

  /// Called when the app is foregrounded/online again: reconcile pending
  /// terminal actions and reconcile any prompt that should still be active.
  Future<void> onForeground() async {
    await _reconcileAll();
  }

  /// Queue a terminal action that must reach the DB (termination
  /// reconciliation). Retries while online; stops when a terminal row is read.
  void queueTerminal(String callId, String actorId, String action) {
    _pending[callId] = _PendingAction(actorId, action);
    _startReconcile();
    unawaited(_reconcileOne(callId));
  }

  Future<void> _reconcileAll() async {
    if (_pending.isEmpty) return;
    if (!ConnectionMonitor.isOnline.value) return;
    final entries = _pending.entries.toList();
    for (final e in entries) {
      final status = await _reconcileOne(e.key);
      if (status == CallReconcileStatus.applied ||
          status == CallReconcileStatus.alreadyTerminal ||
          status == CallReconcileStatus.rejected) {
        _pending.remove(e.key);
      }
    }
    if (_pending.isEmpty) _stopReconcile();
  }

  Future<CallReconcileStatus> _reconcileOne(String callId) async {
    final action = _pending[callId];
    if (action == null) return CallReconcileStatus.deferred;
    final status = await CallSessionReconcile.applyTerminal(
      callId: callId,
      actorId: action.actorId,
      action: action.action,
    );
    _pending.remove(callId);
    if (status != CallReconcileStatus.applied) {
      return status;
    }
    // Reconcile the authoritative row and notify so callers can reflect it.
    final row = await CallSessionReconcile.readAuthoritative(callId);
    if (row != null && row.status.terminal) {
      onReconciliation?.call(row);
    }
    return status;
  }

  bool hasPending(String callId) => _pending.containsKey(callId);

  /// Reset the registry (called on explicit session end to drop stale entries).
  void reset(String callId) {
    _prompted.remove(callId);
    _pending.remove(callId);
  }

  /// Pause the registry when the screen is disposed without a terminal action.
  void release(String callId) => reset(callId);
}

class _PendingAction {
  _PendingAction(this.actorId, this.action);

  final String actorId;
  final String action;
}

/// A tiny helper the app calls once on lifecycle/online changes so the global
/// registry reconciles. Safe to call from both `BroApp` and screen observers.
class CallLifecycleSync {
  static void onAppResumed() {
    unawaited(CallSessionLifecycle.instance.onForeground());
  }

  static void onAppBackgrounded() {
    CallSessionLifecycle.instance.onBackground();
  }

  static void scheduleTerminal({
    required String callId,
    required String actorId,
    required String action,
  }) {
    CallSessionLifecycle.instance.queueTerminal(callId, actorId, action);
  }

  static void releaseCall(String callId) {
    CallSessionLifecycle.instance.release(callId);
  }
}
