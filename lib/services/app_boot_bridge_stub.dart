/// Non-web stub for the application boot bridge.
///
/// The HTML splash only exists on web. On every other platform these calls
/// are harmless no-ops so `main.dart` can call into the bridge unconditionally.
library;

/// Reports a boot stage to the surrounding HTML splash (web only).
///
/// Stages are intentionally user-safe labels; see the web implementation for
/// the allow-list. Non-web platforms ignore the call.
void reportBootStage(String stage) {}

/// Tells the HTML splash that Flutter is interactive and it should begin the
/// handoff fade. Non-web platforms ignore the call.
void appBootReady() {}
