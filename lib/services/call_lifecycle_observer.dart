import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models/call_record.dart';
import 'call_lifecycle.dart';
import 'call_session_reconcile.dart';

/// Shared `WidgetsBindingObserver` wiring for any call screen.
///
/// Keeps the call lifecycle honest across resume/pause without each screen
/// re-implementing it: on background it clears transient prompts; on resume it
/// reconciles any terminal action that failed to reach the DB.
mixin CallLifecycleObserver {
  String get callId;
  String get actorId;

  /// Called after a reconciliation resolves the row to a terminal state the
  /// screen may have missed (e.g. peer cancelled while this device was closed).
  void onCallRowChanged(CallRecord record);

  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(CallSessionLifecycle.instance.onForeground());
        // Even with no pending terminal action, re-read the authoritative row
        // for the active call on resume so a peer-ended call is surfaced (the
        // screen's status poll may be delayed or the channel may not have
        // delivered the terminal event while backgrounded).
        unawaited(_refreshCallRow());
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        CallSessionLifecycle.instance.onBackground();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _refreshCallRow() async {
    final row = await CallSessionReconcile.readAuthoritative(callId);
    if (row != null) onCallRowChanged(row);
  }
}
