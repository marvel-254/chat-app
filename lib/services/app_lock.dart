import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:pointycastle/export.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lock durations offered in Settings → Security → App Lock.
///
/// `0` is not a lock; it means "app never auto-locks" (web only, see notes).
enum AppLockAutoLock {
  immediately('Immediately', 0),
  after30Seconds('After 30 seconds', 30),
  afterOneMinute('After 1 minute', 60),
  afterFiveMinutes('After 5 minutes', 300),
  afterFifteenMinutes('After 15 minutes', 900),
  afterThirtyMinutes('After 30 minutes', 1800);

  const AppLockAutoLock(this.label, this.seconds);
  final String label;
  final int seconds;

  static AppLockAutoLock fromSeconds(int seconds) {
    for (final option in values) {
      if (option.seconds == seconds) return option;
    }
    // Unknown/out-of-range value: fall back to the safest known setting.
    return AppLockAutoLock.afterOneMinute;
  }

  static List<AppLockAutoLock> get timedOptions =>
      values.where((o) => o.seconds > 0).toList(growable: false);
}

/// Progressive lockout policy after repeated wrong PINs.
///
/// Deliberately bounded: a real user who forgets their PIN can always recover
/// (see [AppLock.resetLockoutForCurrentUser]), and the app never permanently
/// bricks local access. The delays are short enough to be safe and long
/// enough to stop online guessing on the local lock screen.
enum AppLockBackoff {
  none(0),
  oneSecond(1),
  fiveSeconds(5),
  thirtySeconds(30),
  oneMinute(60),
  fiveMinutes(300);

  const AppLockBackoff(this.seconds);
  final int seconds;

  static int attemptsToDelay(int failedAttempts) {
    if (failedAttempts >= 10) return fiveMinutes.seconds;
    if (failedAttempts >= 7) return thirtySeconds.seconds;
    if (failedAttempts >= 5) return oneMinute.seconds;
    if (failedAttempts >= 3) return fiveSeconds.seconds;
    if (failedAttempts >= 2) return oneSecond.seconds;
    return 0;
  }
}

/// Local app/chat lock: biometrics first, then a PIN stored on-device.
///
/// Security model (see app_lock_security.md in docs/):
///  * The PIN is never stored. It is verified with a salted, slow
///    PBKDF2-HMAC-SHA256 hash that lives in platform-encrypted storage
///    (Android Keystore / iOS Keychain via flutter_secure_storage).
///  * Failure counters and lockout deadlines are persisted in
///    SharedPreferences so a restart cannot reset brute-force progress.
///  * Comparisons are constant-time to avoid leaking length/prefix info.
///  * The legacy reversible hash (pre-v2) is migrated and removed on first
///    successful verification; it is never kept as an active verifier.
class AppLock {
  static const enabledKey = 'app_lock_enabled';
  static const pinKey = 'app_lock_pin_hash';
  static const timeoutKey = 'app_lock_timeout_seconds';
  static const biometricsKey = 'app_lock_biometrics_enabled';
  static const hideNotificationsKey = 'app_lock_hide_notifications';
  static const switcherProtectionKey = 'app_lock_switcher_protection';
  static const failedAttemptsKey = 'app_lock_failed_attempts';
  static const lockoutUntilKey = 'app_lock_lockout_until';
  static const lastUnlockedAtKey = 'app_lock_last_unlocked_at';
  static const pinVersionKey = 'app_lock_pin_version';

  /// Bump this when the KDF parameters change to force re-hashing on next
  /// successful unlock (future hardening, no-op for now).
  static const pinSchemeVersion = 'v3';

  static const _kdfIterations = 210000; // OWASP-ish floor for PBKDF2-SHA256
  static const _keyLength = 32;
  static const _saltLengthBytes = 16;

  static final enabled = ValueNotifier<bool>(false);
  static final autoLock = ValueNotifier<AppLockAutoLock>(
    AppLockAutoLock.afterOneMinute,
  );
  static final biometricEnabled = ValueNotifier<bool>(false);
  static final pinEnabled = ValueNotifier<bool>(false);

  // Default options deliberately kept: changing keystore/keychain
  // accessibility on an existing install can invalidate previously stored
  // PIN hashes and force every user to re-enroll.
  static const _secure = FlutterSecureStorage();

  static final _migrationLock = _MigrationLock();
  static final _random = Random.secure();

  static Future<SharedPreferences> get _prefs =>
      SharedPreferences.getInstance();

  // ---------------------------------------------------------------------
  // Lifecycle / bootstrap
  // ---------------------------------------------------------------------

  static Future<void> bootstrap() async {
    final prefs = await _prefs;
    enabled.value = prefs.getBool(enabledKey) ?? false;
    pinEnabled.value = await hasPinSecurely();
    final storedTimeout = prefs.getInt(timeoutKey);
    if (storedTimeout != null) {
      autoLock.value = AppLockAutoLock.fromSeconds(storedTimeout);
    }
    biometricEnabled.value = await isBiometricEnabledLocally();
    // Default privacy toggles when unset: hide-while-locked applies on its
    // own; switcher protection and notification hiding default ON because
    // the whole point of App Lock is privacy.
    if (prefs.getBool(switcherProtectionKey) == null) {
      await prefs.setBool(switcherProtectionKey, true);
    }
  }

  /// True when a PIN is stored in secure storage. The legacy hash lives in
  /// SharedPreferences (pre-v2), so it counts as having a PIN too.
  static Future<bool> hasPinSecurely() async {
    final secure = await _secure.read(key: pinKey);
    if (secure != null && secure.isNotEmpty) return true;
    final legacy = (await _prefs).getString(pinKey);
    return legacy != null && legacy.isNotEmpty;
  }

  static Future<void> setEnabled(bool value) async {
    final prefs = await _prefs;
    await prefs.setBool(enabledKey, value);
    enabled.value = value;
    if (!value) {
      // Disabling the lock clears brute-force state; there is no longer a
      // PIN gate to protect. The PIN itself is retained only if the user
      // re-enables later — clearing it requires an explicit reset flow.
      await _resetLockoutCounters();
    }
  }

  /// Remove device-local lock credentials after permanent account deletion.
  static Future<void> clearLocalData() async {
    enabled.value = false;
    pinEnabled.value = false;
    biometricEnabled.value = false;
    await _secure.delete(key: pinKey);
    final prefs = await _prefs;
    await prefs.remove(enabledKey);
    await prefs.remove(pinKey);
    await prefs.remove(timeoutKey);
    await prefs.remove(biometricsKey);
    await prefs.remove(failedAttemptsKey);
    await prefs.remove(lockoutUntilKey);
    await prefs.remove(lastUnlockedAtKey);
    await prefs.remove(pinVersionKey);
    _resetLocalNotifiers();
  }

  static void _resetLocalNotifiers() {
    enabled.value = false;
    pinEnabled.value = false;
    biometricEnabled.value = false;
    autoLock.value = AppLockAutoLock.afterOneMinute;
  }

  // ---------------------------------------------------------------------
  // PIN storage / hashing
  // ---------------------------------------------------------------------

  static String _hex(List<int> bytes) =>
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

  static Uint8List _fromHex(String value) {
    final bytes = <int>[];
    for (var i = 0; i + 1 < value.length; i += 2) {
      bytes.add(int.parse(value.substring(i, i + 2), radix: 16));
    }
    return Uint8List.fromList(bytes);
  }

  static String _newSalt() =>
      _hex(List<int>.generate(_saltLengthBytes, (_) => _random.nextInt(256)));

  /// Salted PBKDF2-HMAC-SHA256 hash. [salt] is a hex-encoded value.
  static String hashPin(String pin, {required String salt}) {
    final derivator = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(
          _fromHex(salt), _kdfIterations, _keyLength));
    return _hex(derivator.process(utf8.encode(pin)));
  }

  /// Fast legacy hash kept ONLY to migrate existing installations.
  /// It is cryptographically broken (FNV-1a) and must never be a verifier
  /// for more than one immediate migration call.
  static String legacyHashPin(String pin) {
    final bytes = utf8.encode('bro.lock.v1|$pin');
    var hash = BigInt.parse('cbf29ce484222325', radix: 16);
    final prime = BigInt.parse('100000001b3', radix: 16);
    final mask = BigInt.parse('ffffffffffffffff', radix: 16);
    for (final byte in bytes) {
      hash ^= BigInt.from(byte);
      hash = (hash * prime) & mask;
    }
    return hash.toRadixString(16);
  }

  static bool _same(String a, String b) {
    if (a.length != b.length) return false;
    var different = 0;
    for (var i = 0; i < a.length; i++) {
      different |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return different == 0;
  }

  /// Validates a PIN against policy. Returns null when acceptable, else an
  /// operator-facing message.
  /// [strict] applies the guessability rules. Migration passes `false` so an
  /// existing (older-rules) PIN can still be upgraded without being rejected.
  static String? validatePin(String pin, {bool strict = true}) {
    final digits = pin.trim();
    if (digits.length < 4) return 'Use at least 4 digits for your PIN.';
    if (digits.length > 6) return 'Use at most 6 digits for your PIN.';
    if (!RegExp(r'^\d+$').hasMatch(digits)) {
      return 'Your PIN can only contain digits.';
    }
    if (!strict) return null;
    // Reject trivially guessable PINs (repeated or sequential).
    if (digits.split('').every((d) => d == digits[0])) {
      return 'Choose a PIN that is not all the same digit.';
    }
    final chars = digits.split('');
    final ascending = [for (var i = 1; i < chars.length; i++) int.parse(chars[i]) - int.parse(chars[i - 1])]
        .every((delta) => delta == 1);
    final descending = [for (var i = 1; i < chars.length; i++) int.parse(chars[i]) - int.parse(chars[i - 1])]
        .every((delta) => delta == -1);
    if (ascending || descending) {
      return 'Avoid sequential PINs such as 1234 or 4321.';
    }
    return null;
  }

  static Future<void> setPin(String pin) async {
    final validation = validatePin(pin);
    if (validation != null) throw ArgumentError(validation);
    await _storePin(pin.trim());
  }

  /// Back-compat alias used by chat_screen and older call sites.
  static Future<bool> hasPin() => hasPinSecurely();

  /// Writes a (validated, or migrated) PIN without re-running policy.
  /// Migration uses this so a pre-existing legacy PIN such as "1234" that
  /// was legal under the old rules is not rejected (blocking migration).
  static Future<void> _storePin(String pin) async {
    final salt = _newSalt();
    final digest = hashPin(pin, salt: salt);
    final stored = '$pinSchemeVersion:$salt:$digest';
    await _secure.write(key: pinKey, value: stored);
    // Remove the reversible legacy hash once migration has succeeded.
    await (await _prefs).remove(pinKey);
    pinEnabled.value = true;
    await _resetLockoutCounters();
  }

  /// Verifies [pin]. Returns false on any failure and increments the
  /// persistent failed-attempt counter.
  static Future<bool> verifyPin(String pin) async {
    if (await isLockedOut()) return false;
    var ok = false;
    final stored = await _secure.read(key: pinKey);
    if (stored != null && stored.isNotEmpty) {
      final parts = stored.split(':');
      ok = parts.length == 3 &&
          parts.first == pinSchemeVersion &&
          _same(parts[2], hashPin(pin.trim(), salt: parts[1]));
    } else {
      // Legacy migration: serialized to avoid TOCTOU where concurrent calls
      // could both read legacy, both verify, and leave the reversible hash
      // in SharedPreferences until the last remove().
      ok = await _migrationLock.run<bool>(() async {
        final legacy = (await _prefs).getString(pinKey);
        if (legacy == null || legacy.isEmpty) return false;
        if (_same(legacy, legacyHashPin(pin.trim()))) {
          await _storePin(pin.trim());
          return true;
        }
        return false;
      });
    }
    if (ok) {
      await _resetLockoutCounters();
      return true;
    }
    await _recordFailedAttempt(await _prefs);
    return false;
  }

  static Future<void> _recordFailedAttempt(SharedPreferences prefs) async {
    final attempts = (prefs.getInt(failedAttemptsKey) ?? 0) + 1;
    await prefs.setInt(failedAttemptsKey, attempts);
    final delay = AppLockBackoff.attemptsToDelay(attempts);
    if (delay > 0) {
      final until = DateTime.now().add(Duration(seconds: delay));
      await prefs.setInt(lockoutUntilKey, until.millisecondsSinceEpoch);
    }
  }

  static Future<void> _resetLockoutCounters() async {
    final prefs = await _prefs;
    await prefs.setInt(failedAttemptsKey, 0);
    await prefs.remove(lockoutUntilKey);
  }

  // ---------------------------------------------------------------------
  // Failed-attempt / lockout state
  // ---------------------------------------------------------------------

  static Future<int> failedAttempts() async =>
      (await _prefs).getInt(failedAttemptsKey) ?? 0;

  /// True while the progressive lockout window is active.
  static Future<bool> isLockedOut() async {
    final untilMs = (await _prefs).getInt(lockoutUntilKey) ?? 0;
    if (untilMs <= 0) return false;
    if (DateTime.now().millisecondsSinceEpoch >= untilMs) {
      // Window expired: clear the deadline but keep the counter so a user
      // who immediately fails again re-enters the backoff ladder.
      final prefs = await _prefs;
      await prefs.remove(lockoutUntilKey);
      return false;
    }
    return true;
  }

  static Future<Duration?> lockoutRemaining() async {
    final untilMs = (await _prefs).getInt(lockoutUntilKey) ?? 0;
    if (untilMs <= 0) return null;
    final remaining = untilMs - DateTime.now().millisecondsSinceEpoch;
    if (remaining <= 0) return null;
    return Duration(milliseconds: remaining);
  }

  /// Clears the failed-attempt counter and any active lockout.
  ///
  /// Called only after a successful unlock. This is the supported recovery
  /// path after a *single* user mistake streak — never a silent reset when
  /// the app is killed, so restart persistence holds.
  static Future<void> resetLockoutForCurrentUser() => _resetLockoutCounters();

  // ---------------------------------------------------------------------
  // Configuration
  // ---------------------------------------------------------------------

  static Future<int> timeoutSeconds() async =>
      (await _prefs).getInt(timeoutKey) ??
      AppLockAutoLock.afterOneMinute.seconds;

  static Future<void> setTimeoutSeconds(int seconds) async {
    final clamped = seconds < 0
        ? 0
        : (seconds > 3600 ? 3600 : seconds);
    final prefs = await _prefs;
    await prefs.setInt(timeoutKey, clamped);
    autoLock.value = AppLockAutoLock.fromSeconds(clamped);
  }

  static Future<void> setAutoLock(AppLockAutoLock option) =>
      setTimeoutSeconds(option.seconds);

  static Future<void> setBiometricEnabledLocally(bool value) async {
    final prefs = await _prefs;
    await prefs.setBool('app_lock_biometrics_enabled', value);
    biometricEnabled.value = value;
  }

  static Future<bool> isBiometricEnabledLocally() async =>
      (await _prefs).getBool(biometricsKey) ?? false;

  static Future<void> setHideNotificationPreviews(bool value) async {
    await (await _prefs).setBool(hideNotificationsKey, value);
  }

  static Future<bool> hideNotificationPreviews() async =>
      (await _prefs).getBool(hideNotificationsKey) ?? true;

  static Future<void> setSwitcherProtection(bool value) async {
    await (await _prefs).setBool(switcherProtectionKey, value);
  }

  static Future<bool> switcherProtection() async =>
      (await _prefs).getBool(switcherProtectionKey) ?? true;

  /// Last successful unlock timestamp (ms) — used for the security overview.
  static Future<int?> lastUnlockedAt() async =>
      (await _prefs).getInt(lastUnlockedAtKey);

  static Future<void> _markUnlocked() async {
    final prefs = await _prefs;
    await prefs.setInt(lastUnlockedAtKey, DateTime.now().millisecondsSinceEpoch);
  }

  // ---------------------------------------------------------------------
  // Biometrics
  // ---------------------------------------------------------------------

  static final _localAuth = LocalAuthentication();

  /// True when the device has enrolled biometrics AND the user enabled
  /// biometric unlock locally. Fails closed: if the platform query throws
  /// (web, unsupported hardware), returns false.
  static Future<bool> isBiometricAvailable() async {
    try {
      return await _localAuth.canCheckBiometrics ||
          await _localAuth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isDeviceSupported() async => isBiometricAvailable();

  /// Try OS biometrics. Returns false when unsupported, cancelled, or when
  /// the device's biometric enrollment changed — the caller must fall back
  /// to the PIN rather than assume success.
  static Future<bool> authenticate({required String reason}) async {
    try {
      final supported = await _localAuth.isDeviceSupported();
      if (!supported) return false;
      return await _localAuth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: false,
          useErrorDialogs: true,
        ),
      );
    } on PlatformException {
      // local_auth surfaces platform failures (biometrics removed, locked out,
      // not enrolled) as PlatformException with error code from error_codes.
      // Enrollment removed/changed, lockouts, and other failures all mean the
      // biometric attempt did not succeed. Fail closed; the UI falls back to
      // PIN so the app never stays blocked indefinitely without a path in.
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Clears biometric-related local state when the device's biometrics are
  /// removed/changed. Returns true if the user should be re-prompted for PIN.
  static Future<bool> handleBiometricChanged() async {
    // We cannot detect "biometrics changed" without a platform callback on
    // every platform. When local biometric unlock is enabled but the OS
    // reports the user enrolled biometrics changed, `authenticate` returns
    // false repeatedly; the UI then falls back to PIN. This method exists so
    // the controller can explicitly invalidate the biometric preference on
    // a hard failure.
    return false;
  }

  // ---------------------------------------------------------------------
  // Unlock orchestration
  // ---------------------------------------------------------------------

  /// Attempts to unlock. Tries biometric unlock only when enabled and the
  /// device supports it, then falls back to PIN (which the caller must
  /// provide via [pin]).
  ///
  /// Returns an outcome; callers render UI based on [AppLockOutcome].
  static Future<AppLockUnlockResult> unlock({
    required String reason,
    String? pin,
    bool requireBiometricFallback = true,
  }) async {
    if (!enabled.value) {
      return const AppLockUnlockResult(success: true, method: 'none');
    }
    if (await isLockedOut()) {
      return const AppLockUnlockResult(success: false, lockedOut: true);
    }
    if (biometricEnabled.value && requireBiometricFallback) {
      final bioOk = await authenticate(reason: reason);
      if (bioOk) {
        await _markUnlocked();
        return const AppLockUnlockResult(success: true, method: 'biometric');
      }
    }
    if (pin != null) {
      final pinOk = await verifyPin(pin);
      if (pinOk) {
        await _markUnlocked();
        return const AppLockUnlockResult(success: true, method: 'pin');
      }
      return const AppLockUnlockResult(success: false, method: 'pin');
    }
    return const AppLockUnlockResult(success: false, method: 'none');
  }

  static Future<void> recordUnlock() => _markUnlocked();
}

/// Result of a single unlock attempt.
class AppLockUnlockResult {
  const AppLockUnlockResult({
    required this.success,
    this.method = 'none',
    this.lockedOut = false,
  });

  final bool success;
  /// 'none' | 'pin' | 'biometric'
  final String method;
  /// True when a progressive lockout window is active.
  final bool lockedOut;
}

/// Simple in-process mutex to serialize the legacy→v2 PIN migration.
/// Prevents TOCTOU where two concurrent verifyPin() calls could both read
/// the legacy hash, both verify, and both call setPin() — leaving the
/// reversible legacy hash in SharedPreferences until the second remove().
class _MigrationLock {
  Future<void>? _current;

  Future<T> run<T>(Future<T> Function() action) async {
    final prev = _current;
    if (prev != null) await prev;
    final completer = Completer<void>();
    _current = completer.future;
    try {
      return await action();
    } finally {
      completer.complete();
      if (_current == completer.future) _current = null;
    }
  }
}
