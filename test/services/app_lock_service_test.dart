import 'package:bro_chat/services/app_lock.dart';
import 'package:bro_chat/services/app_lock_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockFlutterSecureStoragePlatform extends MockPlatformInterfaceMixin
    implements FlutterSecureStoragePlatform {
  final Map<String, String> _data = {};

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async {
    _data[key] = value;
  }

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async =>
      _data[key];

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async =>
      _data.containsKey(key);

  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async =>
      Map<String, String>.from(_data);

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async {
    _data.remove(key);
  }

  @override
  Future<void> deleteAll({required Map<String, String> options}) async {
    _data.clear();
  }

  @override
  Future<SecureStorageUpgradeStatus> checkUpgradeStatus({
    required Map<String, String> options,
  }) async =>
      SecureStorageUpgradeStatus.unsupported;
}

void main() {
  late MockFlutterSecureStoragePlatform mockSecure;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  setUpAll(() {
    mockSecure = MockFlutterSecureStoragePlatform();
    FlutterSecureStoragePlatform.instance = mockSecure;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    mockSecure._data.clear();
    AppLock.enabled.value = false;
    AppLock.biometricEnabled.value = false;
    AppLock.pinEnabled.value = false;
    AppLock.autoLock.value = AppLockAutoLock.afterOneMinute;
    // Reset the controller singleton between tests (its notifiers are
    // deliberately not disposed, so we re-arm them directly).
    AppLockController.instance.locked.value = false;
    AppLockController.instance.authInProgress.value = false;
  });

  group('AppLock service', () {
    test('setPin + verifyPin roundtrip works', () async {
      await AppLock.setPin('9082');
      expect(await AppLock.hasPin(), isTrue);
      expect(await AppLock.verifyPin('9082'), isTrue);
      expect(await AppLock.verifyPin('0000'), isFalse);
    });

    test('PIN validation rejects weak PINs', () async {
      await expectLater(() => AppLock.setPin('1111'), throwsArgumentError);
      await expectLater(() => AppLock.setPin('1234'), throwsArgumentError);
      await expectLater(() => AppLock.setPin('4321'), throwsArgumentError);
      await expectLater(() => AppLock.setPin('123'), throwsArgumentError);
      await expectLater(() => AppLock.setPin('1234567'), throwsArgumentError);
      await expectLater(() => AppLock.setPin('12a4'), throwsArgumentError);
    });

    test('failed attempts persist and trigger progressive lockout', () async {
      await AppLock.setPin('9082');

      expect(await AppLock.verifyPin('0000'), isFalse);
      expect(await AppLock.failedAttempts(), 1);
      expect(await AppLock.isLockedOut(), isFalse);

      expect(await AppLock.verifyPin('0000'), isFalse);
      expect(await AppLock.failedAttempts(), 2);
      expect(await AppLock.isLockedOut(), isTrue);
      final rem = await AppLock.lockoutRemaining();
      expect(rem, isNotNull);
      // At least ~1s remaining; tolerate elapsed time and second-truncation.
      expect(rem!.inMilliseconds, greaterThan(0));
      expect(rem.inSeconds, lessThanOrEqualTo(1));

      // Window expires → not locked out but counter retained
      await Future.delayed(const Duration(seconds: 2));
      expect(await AppLock.isLockedOut(), isFalse);
      expect(await AppLock.failedAttempts(), 2);

      // Third wrong attempt escalates to 5s (counter retained through the
      // 1s window, so the next increment lands at attempt 3 → 5s).
      expect(await AppLock.verifyPin('0000'), isFalse);
      expect(await AppLock.failedAttempts(), 3);
      expect(await AppLock.isLockedOut(), isTrue);
      final rem2 = await AppLock.lockoutRemaining();
      // Tolerate elapsed time / second truncation when reading the tail.
      expect(rem2!.inSeconds, greaterThanOrEqualTo(4));
      expect(rem2.inSeconds, lessThanOrEqualTo(5));
    });

    test('successful unlock resets failed attempts and lockout', () async {
      await AppLock.setPin('9082');
      await AppLock.resetLockoutForCurrentUser();
      await AppLock.verifyPin('0000');
      await AppLock.verifyPin('0000');
      expect(await AppLock.isLockedOut(), isTrue);

      // An active lockout rejects ALL attempts (including the correct PIN),
      // so reset the window first, then confirm a correct PIN clears the
      // counter — this is the "mistake streak then success recovers"
      // recovery path.
      await AppLock.resetLockoutForCurrentUser();

      expect(await AppLock.verifyPin('9082'), isTrue);
      expect(await AppLock.failedAttempts(), 0);
      expect(await AppLock.isLockedOut(), isFalse);
    });

    test('setTimeoutSeconds persists and reads back', () async {
      await AppLock.setTimeoutSeconds(300);
      expect(await AppLock.timeoutSeconds(), 300);
      expect(AppLock.autoLock.value.seconds, 300);
    });

    test('setAutoLock from enum works', () async {
      await AppLock.setAutoLock(AppLockAutoLock.afterFiveMinutes);
      expect(await AppLock.timeoutSeconds(), 300);
      expect(AppLock.autoLock.value, AppLockAutoLock.afterFiveMinutes);
    });

    test('biometric toggle persists', () async {
      await AppLock.setBiometricEnabledLocally(true);
      expect(await AppLock.isBiometricEnabledLocally(), isTrue);
      expect(AppLock.biometricEnabled.value, isTrue);

      await AppLock.setBiometricEnabledLocally(false);
      expect(await AppLock.isBiometricEnabledLocally(), isFalse);
    });

    test('privacy preferences persist', () async {
      await AppLock.setHideNotificationPreviews(false);
      expect(await AppLock.hideNotificationPreviews(), isFalse);

      await AppLock.setSwitcherProtection(false);
      expect(await AppLock.switcherProtection(), isFalse);
    });

    test('clearLocalData removes all state', () async {
      await AppLock.setPin('9082');
      await AppLock.setEnabled(true);
      await AppLock.setBiometricEnabledLocally(true);
      await AppLock.setTimeoutSeconds(600);
      // 2 failed attempts then clear
      await AppLock.verifyPin('0000');
      await AppLock.verifyPin('0000');
      expect(await AppLock.failedAttempts(), 2);

      await AppLock.clearLocalData();

      expect(await AppLock.hasPin(), isFalse);
      expect(AppLock.enabled.value, isFalse);
      expect(AppLock.biometricEnabled.value, isFalse);
      expect(await AppLock.failedAttempts(), 0);
    });
  });

  group('AppLockController', () {
    test('init restores enabled state → starts locked', () async {
      SharedPreferences.setMockInitialValues({'app_lock_enabled': true});
      mockSecure._data['app_lock_pin_hash'] = 'v3:salt:hash';

      await AppLockController.instance.init();

      expect(AppLock.enabled.value, isTrue);
      expect(AppLockController.instance.isLocked, isTrue);
    });

    test('init starts unlocked when disabled', () async {
      SharedPreferences.setMockInitialValues({'app_lock_enabled': false});
      await AppLockController.instance.init();
      expect(AppLockController.instance.isLocked, isFalse);
    });

    test('setEnabled controls locked state', () async {
      await AppLockController.instance.init();
      await AppLockController.instance.setEnabled(true);
      expect(AppLockController.instance.isLocked, isTrue);
      expect(AppLock.enabled.value, isTrue);

      await AppLockController.instance.setEnabled(false);
      expect(AppLockController.instance.isLocked, isFalse);
      expect(AppLock.enabled.value, isFalse);
    });

    test('lockNow locks then onUnlocked unlocks', () async {
      await AppLockController.instance.init();
      await AppLockController.instance.setEnabled(true);
      AppLockController.instance.lockNow();
      expect(AppLockController.instance.isLocked, isTrue);

      // onUnlocked() is void + unawaited internally; allow a tick.
      AppLockController.instance.onUnlocked();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(AppLockController.instance.isLocked, isFalse);
    });

    test('onAccountChanged clears locked state when signed out', () async {
      await AppLockController.instance.init();
      await AppLockController.instance.setEnabled(true);
      AppLockController.instance.onUnlocked();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(AppLockController.instance.isLocked, isFalse);

      await AppLockController.instance.onAccountChanged(signedIn: false);
      expect(AppLockController.instance.isLocked, isFalse);
    });

    test('isProtectedLocation correctly identifies protected routes', () {
      expect(AppLockController.isProtectedLocation('/chat/abc'), isTrue);
      expect(AppLockController.isProtectedLocation('/chat/abc?foo=1'), isTrue);
      expect(AppLockController.isProtectedLocation('/conversation/123'), isTrue);
      expect(AppLockController.isProtectedLocation('/login'), isFalse);
      expect(AppLockController.isProtectedLocation('/reset-password'), isFalse);
      expect(AppLockController.isProtectedLocation('/mfa-challenge'), isFalse);
      expect(AppLockController.isProtectedLocation('/conversations'), isFalse);
      expect(AppLockController.isProtectedLocation('/'), isFalse);
    });
  });
}
