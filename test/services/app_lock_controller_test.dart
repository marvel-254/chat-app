import 'package:bro_chat/services/app_lock.dart';
import 'package:bro_chat/services/app_lock_controller.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pure-logic tests for the controller that do not need widgets or platform
/// channels: the protected-route predicate.
void main() {
  test('protected locations are only conversation routes', () {
    expect(AppLockController.isProtectedLocation('/chat/abc'), isTrue);
    expect(AppLockController.isProtectedLocation('/chat/abc?foo=1'), isTrue);
    expect(AppLockController.isProtectedLocation('/conversation/abc'), isTrue);
    // Public routes must stay reachable while locked so auth/recovery works.
    expect(AppLockController.isProtectedLocation('/login'), isFalse);
    expect(AppLockController.isProtectedLocation('/reset-password'), isFalse);
    expect(AppLockController.isProtectedLocation('/mfa-challenge'), isFalse);
    expect(AppLockController.isProtectedLocation('/conversations'), isFalse);
    expect(AppLockController.isProtectedLocation('/'), isFalse);
  });

  test('app lock enum is exhaustive with documented options', () {
    expect(AppLockAutoLock.values, hasLength(6));
    expect(AppLockAutoLock.immediately.seconds, 0);
    expect(AppLockAutoLock.afterThirtyMinutes.seconds, 1800);
  });
}
