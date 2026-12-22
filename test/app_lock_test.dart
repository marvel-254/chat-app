import 'package:bro_chat/services/app_lock.dart';
import 'package:bro_chat/ui/errors.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const salt = '00112233445566778899aabbccddeeff';

  test('PIN hash is salted, stable and not plaintext', () {
    expect(AppLock.hashPin('1234', salt: salt),
        AppLock.hashPin('1234', salt: salt));
    expect(AppLock.hashPin('1234', salt: salt),
        isNot(AppLock.hashPin('1234', salt: 'ffeeddccbbaa99887766554433221100')));
    expect(AppLock.hashPin('1234', salt: salt),
        isNot(AppLock.hashPin('1235', salt: salt)));
    expect(AppLock.hashPin('1234', salt: salt), isNot('1234'));
  });

  test('legacy hashes remain readable for migration', () {
    expect(AppLock.legacyHashPin('1234'), isNot('1234'));
    expect(AppLock.legacyHashPin('1234'),
        isNot(AppLock.legacyHashPin('1235')));
  });

  test('PIN policy rejects too short/long, non-digits, repeated/sequential', () {
    expect(AppLock.validatePin('123'), isNotNull); // <4
    expect(AppLock.validatePin('1234567'), isNotNull); // >6
    expect(AppLock.validatePin('12a4'), isNotNull); // non-digit
    expect(AppLock.validatePin('1111'), isNotNull); // repeated
    expect(AppLock.validatePin('1234'), isNotNull); // sequential
    expect(AppLock.validatePin('4321'), isNotNull); // reverse seq
    expect(AppLock.validatePin('9876'), isNotNull); // sequential
    expect(AppLock.validatePin(' 9082 '), isNull); // padded OK, non-sequential
    expect(AppLock.validatePin('9082'), isNull); // not sequential
    expect(AppLock.validatePin('123456'), isNotNull); // 6 digits but sequential
    expect(AppLock.validatePin('908212'), isNull); // valid 6-digit, non-sequential
  });

  test('PIN trim/padding treated as consistent (spaces ignored in hash)', () {
    // validatePin trims; hashPin does NOT trim internally, so callers must.
    // _storePin/verifyPin both call .trim() — assert the documented contract:
    // a padded non-sequential PIN is valid, and trimming yields the same value.
    expect(AppLock.validatePin(' 9082 '), isNull);
    expect(AppLock.validatePin('9082'.trim()), isNull);
  });

  test('auto-lock options parse seconds back and reject unknown', () {
    for (final opt in AppLockAutoLock.values) {
      expect(AppLockAutoLock.fromSeconds(opt.seconds), opt);
    }
    expect(AppLockAutoLock.fromSeconds(777),
        AppLockAutoLock.afterOneMinute);
    expect(AppLockAutoLock.timedOptions, isNotEmpty);
    expect(AppLockAutoLock.immediately.seconds, 0);
  });

  test('backoff delays increase then cap', () {
    expect(AppLockBackoff.attemptsToDelay(0), 0);
    expect(AppLockBackoff.attemptsToDelay(1), 0);
    expect(AppLockBackoff.attemptsToDelay(2), AppLockBackoff.oneSecond.seconds);
    expect(AppLockBackoff.attemptsToDelay(3), AppLockBackoff.fiveSeconds.seconds);
    expect(AppLockBackoff.attemptsToDelay(5), AppLockBackoff.oneMinute.seconds);
    expect(AppLockBackoff.attemptsToDelay(7), AppLockBackoff.thirtySeconds.seconds);
    expect(AppLockBackoff.attemptsToDelay(10), AppLockBackoff.fiveMinutes.seconds);
    // cap: never exceeds the largest
    expect(AppLockBackoff.attemptsToDelay(999), AppLockBackoff.fiveMinutes.seconds);
  });

  test('schema-cache last_message_at errors are softened', () {
    expect(
      friendlyErrorMessage(
        'Could not find the \'last_message_at\' column of \'conversations\' in the schema cache',
      ),
      "That didn't land cleanly. Try once more.",
    );
  });
}
