import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/call_exception.dart';
import '../models/call_record.dart';
import 'calls.dart';

/// Outcome of reconciling the authoritative [CallRecord] with a local intent.
///
/// The DB (`advance_bro_call`) is the source of truth; this helper turns a
/// locally-triggered terminal action into a "best effort" write plus a
/// reconciliation step that retries and, when the row already moved on,
/// reports the real outcome instead of throwing.
enum CallReconcileStatus {
  /// The terminal action was accepted by the DB.
  applied,

  /// The DB already had a terminal state different from the intended one;
  /// [record] is the authoritative row (e.g. caller cancelled, callee accepted).
  alreadyTerminal,

  /// The action could not be reached (offline, timeout, JWT). The row may still
  /// be non-terminal; reconciliation is pending.
  deferred,

  /// The action was rejected by the DB and is not retryable (e.g. invalid
  /// transition); [record] is the current row when recoverable.
  rejected,
}

/// Exceptions raised with actionable, user-facing text.
class CallReconcileFailure implements Exception {
  const CallReconcileFailure(this.message, {this.record});
  final String message;
  final CallRecord? record;

  @override
  String toString() => 'CallReconcileFailure: $message';
}

/// Retry-aware terminal-action helper shared by both call screens.
///
/// Guarantees:
///  * Never makes media/resource cleanup depend on a successful DB write.
///  * Retries transient failures a bounded number of times.
///  * Distinguishes "row already terminal" from "action failed".
///  * Never logs SDP, credentials, or media — only call ids/statuses.
class CallSessionReconcile {
  CallSessionReconcile._();

  static const int maxAttempts = 3;

  /// Test seams: defaults to the real Supabase-backed [Calls]. Override with
  /// `setFakeActions` in tests so reconciliation is verifiable without a server.
  @visibleForTesting
  static Future<CallRecord> Function(String callId, String action)? fakeAdvance;

  @visibleForTesting
  static Future<CallRecord?> Function(String callId)? fakeGet;

  @visibleForTesting
  static void resetSeams() {
    fakeAdvance = null;
    fakeGet = null;
  }

  /// Reads the authoritative call row without throwing, honoring the test
  /// seam. Used by [CallSessionLifecycle] after a terminal apply so it can
  /// surface the real outcome (e.g. peer cancelled) on the open screen.
  static Future<CallRecord?> readAuthoritative(String callId) async {
    final getFn = fakeGet ?? Calls.get;
    try {
      return await getFn(callId);
    } catch (_) {
      return null;
    }
  }

  /// Apply a terminal action (`end`/`reject`/`fail`) with retry and
  /// reconciliation. Returns the authoritative record when known.
  static Future<CallReconcileStatus> applyTerminal({
    required String callId,
    required String actorId,
    required String action, // 'end' | 'reject' | 'fail'
    void Function(String category)? onDiagnostic,
  }) async {
    if (actorId.isEmpty) {
      return CallReconcileStatus.deferred;
    }
    var last = CallReconcileStatus.deferred;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        final advance =
            fakeAdvance ?? ((id, act) async => await Calls.advance(id, act));
        await advance(callId, action);
        last = CallReconcileStatus.applied;
        _emit(onDiagnostic, 'reconcile_applied_${action}_$attempt');
        return last;
      } on CallException catch (e) {
        final code = e.code ?? '';
        if (code == '42501') {
          // Guard-raised: caller cancelled / callee accepted, or stale.
          final current = await _read(
            callId,
            onDiagnostic,
            fakeGet ?? Calls.get,
          );
          if (current != null && current.status.terminal) {
            _emit(onDiagnostic, 'reconcile_already_terminal_$action');
            return CallReconcileStatus.alreadyTerminal;
          }
          _emit(onDiagnostic, 'reconcile_rejected_$action');
          return CallReconcileStatus.rejected;
        }
        last = CallReconcileStatus.deferred;
      } on TimeoutException {
        last = CallReconcileStatus.deferred;
      } catch (e) {
        if (attempt == maxAttempts) {
          _emit(onDiagnostic, 'reconcile_unexpected_${e.runtimeType}');
        }
        last = CallReconcileStatus.deferred;
      }
      await Future<void>.delayed(
        Duration(milliseconds: 150 * attempt),
      );
    }
    return last;
  }

  /// Re-read the authoritative row. Never throws.
  static Future<CallRecord?> _read(
    String callId,
    void Function(String)? onDiagnostic,
    Future<CallRecord?> Function(String callId) getFn,
  ) async {
    try {
      return await getFn(callId);
    } catch (e) {
      _emit(onDiagnostic, 'reconcile_read_${e.runtimeType}');
      return null;
    }
  }

  static void _emit(void Function(String)? onDiagnostic, String category) {
    if (onDiagnostic != null) onDiagnostic(category);
    if (kDebugMode) debugPrint('CallReconcile: $category');
  }

  /// True when a call row is still non-terminal and should be reconciled.
  static bool looksOpen(CallRecord record) => !record.status.terminal;
}
