// PushNavigation: routes incoming push notifications to the correct screens.
//
// Extracts navigation orchestration from [main.dart] so the app entry point
// stays minimal. All routing decisions go through this focused module,
// keeping [main.dart] responsible only for wiring the handler.
//
// The decision logic is pure and testable: [resolveLocation] returns the
// location a recipient should land on given the push target and the current
// URI. [PushNavigation.initialize] wires it to the real [GoRouter] in
// production and resolves call/profile records before navigating.
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:go_router/go_router.dart';

import 'calls.dart';
import 'supabase.dart';
import 'push_notifications.dart';
import 'push_message_target.dart';

/// Resolves which location a push target should navigate to.
///
/// Pure logic: given the target and the current URI, returns the location to
/// go to, or `null` when no navigation is needed (already on the right screen,
/// or an incoming call will be pushed separately with its resolved profile).
///
/// - Incoming call: the caller resolves the record/profile and pushes the call
///   screen; a missing/stale record or profile falls back to recent calls.
/// - Missed call: recent-call history, unless already there.
/// - Message: the chat screen, unless already there.
String? resolveLocation(PushMessageTarget target, Uri currentUri) {
  if (target.incoming) {
    final callId = target.callId;
    if (callId == null) return '/recent-calls';
    // The caller (PushNavigation._handlePush) resolves the record and profile.
    // When either is missing it routes to recent calls directly; return null
    // here so the caller can push the call screen with the resolved profile.
    return null;
  }
  if (target.missed) {
    final callId = target.callId;
    if (callId == null) return null;
    if (currentUri.path == '/recent-calls' &&
        currentUri.queryParameters['id'] == callId) {
      return null; // already here.
    }
    return '/recent-calls?id=$callId';
  }
  // Plain message: go to the chat unless already there.
  if (currentUri.path != '/chat/${target.conversationId}') {
    return '/chat/${target.conversationId}';
  }
  return null;
}

/// Handles routing for push notification targets.
///
/// Call [PushNavigation.initialize] once during app startup to wire
/// the [PushNotifications] open handler.
class PushNavigation {
  PushNavigation._();

  static GoRouter? _router;

  /// Configures the router and registers the push open handler.
  static void initialize(GoRouter router) {
    _router = router;
    PushNotifications.setOpenHandler(_handlePush);
    // Expose the current route so the foreground handler can suppress alerts
    // while the user is already viewing the relevant conversation.
    PushNotifications.locationProvider = () =>
        router.routerDelegate.currentConfiguration.lastOrNull?.matchedLocation ??
        '/';
  }

  /// Central handler for all push notification opens.
  static Future<void> _handlePush(PushMessageTarget target) async {
    final router = _router;
    if (router == null) return;

    final currentLocation = router.routerDelegate.currentConfiguration
        .lastOrNull
        ?.matchedLocation ?? '/';

    // Don't interrupt an active call screen.
    if (currentLocation.startsWith('/call/')) return;

    try {
      if (target.incoming) {
        final callId = target.callId;
        if (callId == null) {
          router.go('/recent-calls');
          return;
        }
        final record = await Calls.get(callId);
        if (record == null) {
          // Stale or unavailable call - fall back to recent-call history.
          router.go('/recent-calls?id=$callId');
          return;
        }
        final peer = await Supa.getProfile(record.callerId);
        if (peer == null) {
          // Caller profile unavailable - show recent-call history.
          router.go('/recent-calls?id=$callId');
          return;
        }
        router.push(
          Calls.route(
            target.conversationId,
            callId,
            record.video,
            false,
          ),
          extra: peer,
        );
        return;
      }

      final currentUri = router.routeInformationProvider.value.uri;
      final location = resolveLocation(target, currentUri);
      if (location != null && location != currentLocation) {
        router.go(location);
      }
    } catch (e) {
      debugPrint('PushNavigation: failed to handle push: $e');
      // Fail silently - the app remains usable.
    }
  }
}
