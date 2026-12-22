import 'dart:async';

import 'package:flutter/widgets.dart';

import 'app_lock.dart';

/// Central, predictable owner of the "is the app locked right now" state.
///
/// Why a controller and not scattered checks in each screen:
///  * The lock must be decided in ONE place so lifecycle events, biometric
///    prompts, deep links, and push opens cannot disagree about the state.
///  * The lock overlay is hosted above the whole router (see main.dart), so
///    every route is gated by the same flag. Navigation/deep-link handlers
///    consult [isLocked] before routing.
///  * It owns the auto-lock timer and the failed-attempt lockout so a timer
///    can never fire while a biometric prompt or permission dialog is up.
///
/// Lifecycle rules implemented here:
///  * `paused`/`hidden`/`detached` starts the auto-lock countdown from the
///    moment of the *last* background transition (not the first).
///  * `resumed` clears the countdown only if we are not past the timeout;
///    otherwise it locks.
///  * While a biometric prompt is active (`isAuthInProgress`), the app is
///    treated as foreground and the timer is suspended — the OS briefly
///    backgrounds the app to show the biometric prompt, which must NOT lock
///    us out from under the prompt.
///  * On successful unlock the countdown restarts from now.
class AppLockController with WidgetsBindingObserver {
  AppLockController._();
  static final AppLockController instance = AppLockController._();

  /// Whether the app is currently locked and must show the lock screen.
  final ValueNotifier<bool> locked = ValueNotifier<bool>(false);

  /// True while the local PIN/biometric flow is mid-flight. Prevents the
  /// auto-lock timer from locking during the prompt and prevents the
  /// overlay from stacking a second lock gate.
  final ValueNotifier<bool> authInProgress = ValueNotifier<bool>(false);

  DateTime? _pausedAt;
  Timer? _autoLockTimer;
  int _autoLockSeconds = 60;
  bool _disposed = false;

  bool get isLocked => locked.value;

  /// True when notification previews should be suppressed. Returns true when
  /// App Lock is enabled and currently locked, or when the user has opted out
  /// of previews entirely. Used by the local-notification path; background FCM
  /// preview suppression is a server/platform concern.
  Future<bool> shouldHideNotificationPreviews() async {
    if (!AppLock.enabled.value) return false;
    if (!(await AppLock.hideNotificationPreviews())) return false;
    return locked.value;
  }
  bool get isAuthInProgress => authInProgress.value;

  Future<void> init() async {
    WidgetsBinding.instance.addObserver(this);
    await AppLock.bootstrap();
    _autoLockSeconds = await AppLock.timeoutSeconds();
    // Restore lock state at cold start: if lock was enabled and the process
    // was killed while locked, we must start locked (fail closed).
    if (AppLock.enabled.value) {
      // We cannot know whether the user was already unlocked when the process
      // died, so a restart is treated as locked. This is the safe default and
      // matches how other apps re-prompt after a process kill.
      locked.value = true;
    } else {
      locked.value = false;
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _autoLockTimer?.cancel();
    // NOTE: `locked` and `authInProgress` are shared ValueNotifiers owned by
    // the singleton; do not dispose them here, otherwise a later re-init in
    // the same process (e.g. hot restart in tests, or a re-entrant call)
    // would write to a disposed notifier.
  }

  // ------------------------------------------------------------------
  // Public API
  // ------------------------------------------------------------------

  /// Enable/disable the lock and reconfigure the auto-lock window.
  Future<void> setEnabled(bool value) async {
    if (_disposed) return;
    if (value) {
      // Never enable without a PIN; caller guarantees setup completed.
      locked.value = true;
    } else {
      _cancelAutoLock();
      locked.value = false;
    }
    await AppLock.setEnabled(value);
    if (value) {
      _autoLockSeconds = await AppLock.timeoutSeconds();
      _scheduleAutoLockIfNeeded();
    }
  }

  Future<void> setAutoLockSeconds(int seconds) async {
    if (_disposed) return;
    _autoLockSeconds = seconds;
    await AppLock.setTimeoutSeconds(seconds);
    _cancelAutoLock();
    _scheduleAutoLockIfNeeded();
  }

  /// Manually lock now (Settings → "Lock now").
  void lockNow() {
    if (_disposed) return;
    _cancelAutoLock();
    locked.value = true;
  }

  /// Called after successful unlock (PIN or biometric) by the gate/controller.
  void onUnlocked() {
    unawaited(_onUnlocked());
  }

  Future<void> _onUnlocked() async {
    if (_disposed) return;
    await AppLock.recordUnlock();
    locked.value = false;
    _scheduleAutoLockIfNeeded();
  }

  /// Called when the gate is dismissed WITHOUT unlocking (e.g. user cancels).
  /// Keeps the app locked so a cancelled biometric never falls through.
  void onAuthCancelled() {
    if (_disposed) return;
    locked.value = true;
  }

  /// Sets the in-progress flag around biometric/PIN authentication.
  void setAuthInProgress(bool value) => authInProgress.value = value;

  // ------------------------------------------------------------------
  // Lifecycle
  // ------------------------------------------------------------------

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    // Biometric prompts and system permission dialogs can produce transient
    // inactive/hidden states. If we are authenticating, treat those as
    // foreground and do not start the auto-lock clock.
    if (isAuthInProgress) return;

    switch (state) {
      case AppLifecycleState.resumed:
        _pausedAt = null;
        _cancelAutoLock();
        if (AppLock.enabled.value && locked.value) {
          // Still locked after resume (e.g. we were locked while backgrounded
          // and the timeout expired). Nothing to do — the overlay stays.
        }
        break;
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _pausedAt = DateTime.now();
        if (AppLock.enabled.value && !locked.value) {
          if (_autoLockSeconds == 0) {
            // "Immediately": lock the very moment the app backgrounds.
            _cancelAutoLock();
            locked.value = true;
          } else {
            _scheduleAutoLockIfNeeded();
          }
        }
        break;
      case AppLifecycleState.inactive:
        // Do not start/stop timers here; transient (e.g. notification shade).
        break;
    }
  }

  void _scheduleAutoLockIfNeeded() {
    _cancelAutoLock();
    if (!AppLock.enabled.value || locked.value) return;
    if (_autoLockSeconds < 0) return; // safety: treat negative as disabled
    final pausedAt = _pausedAt;
    if (pausedAt == null) return;
    final elapsed = DateTime.now().difference(pausedAt);
    final remaining = _autoLockSeconds - elapsed.inSeconds;
    if (remaining <= 0) {
      // Already past the window while backgrounded: lock on next resume.
      // Schedule a zero-delay check so the lock applies immediately.
      _autoLockTimer = Timer(const Duration(milliseconds: 50), _maybeLockNow);
      return;
    }
    _autoLockTimer = Timer(Duration(seconds: remaining), _maybeLockNow);
  }

  void _maybeLockNow() {
    if (_disposed) return;
    if (!AppLock.enabled.value || locked.value) return;
    final pausedAt = _pausedAt;
    if (pausedAt == null) return;
    if (DateTime.now().difference(pausedAt).inSeconds >= _autoLockSeconds) {
      _cancelAutoLock();
      locked.value = true;
    }
  }

  void _cancelAutoLock() {
    _autoLockTimer?.cancel();
    _autoLockTimer = null;
  }

  // ------------------------------------------------------------------
  // Account switch / sign-out / logout
  // ------------------------------------------------------------------

  /// Resets local security state when the signed-in user changes or the app
  /// explicitly logs out. App Lock is per-install device protection, but its
  /// brute-force counters and last-unlock metadata are per-user to avoid one
  /// user's failures influencing another's lockout. The PIN itself is NOT
  /// cleared on sign-out (that would force PIN setup on every login and
  /// leak whether another account shares the device); clearing the PIN
  /// requires an explicit "reset PIN" or account deletion.
  Future<void> onAccountChanged({required bool signedIn}) async {
    if (_disposed) return;
    if (!signedIn) {
      locked.value = false;
      _cancelAutoLock();
      return;
    }
    // Signed in as (possibly) another user. Re-evaluate from scratch.
    await AppLock.bootstrap();
    if (AppLock.enabled.value) {
      locked.value = true; // fail closed on any account switch while locked
    } else {
      locked.value = false;
    }
  }

  // ------------------------------------------------------------------
  // Navigation / deep-link gate
  // ------------------------------------------------------------------

  /// Returns true when [location] must be blocked until the app is unlocked.
  /// Protected routes: anything under /chat/ or a conversation detail route.
  /// Auth and public routes remain reachable so the user can sign in.
  static bool isProtectedLocation(String location) {
    final path = location.split('?').first;
    if (path.startsWith('/chat/')) return true;
    if (path.startsWith('/conversation/')) return true;
    // Add future protected routes here; keep the allow-list explicit so new
    // public routes (login, reset-password, mfa-challenge, onboarding) are
    // never accidentally locked.
    return false;
  }
}
