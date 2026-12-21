// Web implementation of the application boot bridge.
//
// The branded entry experience lives in the static HTML (web/index.html) and
// is driven by window.BroSplash (web/js/app-splash.js). This bridge lets the
// Flutter app nudge the status line as it works through real boot stages and
// signal readiness so the HTML splash never hangs or spinner-for-ever.
//
// Only safe user-facing copy ever crosses the bridge. Internal technical
// messages (Supabase errors, SDK names, etc.) are never forwarded.

// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:js' as js;

/// Reports a boot stage to the HTML splash.
///
/// The web splash filters to a small allow-list of user-safe labels, so an
/// unexpected stage id is simply ignored rather than rendered.
void reportBootStage(String stage) {
  final splash = _splash();
  if (splash == null) return;
  try {
    splash.callMethod('setStatus', [stage]);
  } catch (_) {
    // The splash is optional; never break app boot on a UI nicety.
  }
}

/// Tells the HTML splash that Flutter is interactive; it fades out.
void appBootReady() {
  final splash = _splash();
  if (splash == null) return;
  try {
    splash.callMethod('ready');
  } catch (_) {
    // Best-effort handoff; the splash has its own timeout fallback.
  }
}

/// Resolves the window.BroSplash JS object if present.
js.JsObject? _splash() {
  try {
    final value = js.context['BroSplash'];
    return value is js.JsObject ? value : null;
  } catch (_) {
    return null;
  }
}
