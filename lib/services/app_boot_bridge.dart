/// Facade for the application boot bridge.
///
/// Points at [app_boot_bridge_web] on web and a no-op stub everywhere else,
/// so boot-stage reporting and the ready handoff can be called unconditionally
/// from `main.dart`.
library;

export 'app_boot_bridge_stub.dart'
    if (dart.library.js_interop) 'app_boot_bridge_web.dart';
