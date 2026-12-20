import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models/call_record.dart';
import 'call_lifecycle.dart';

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
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        CallSessionLifecycle.instance.onBackground();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }
}
