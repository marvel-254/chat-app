import 'dart:async';

import 'package:bro_chat/services/profile_setup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => resetProfileSetupStatusForTests());

  test('a superseded profile read follows the newest result', () async {
    final firstStarted = Completer<void>();
    final firstResult = Completer<bool>();
    final newestResult = Completer<bool>();
    var requests = 0;

    Future<bool> fetchStatus(String uid) {
      expect(uid, 'user-1');
      requests += 1;
      if (requests == 1) {
        firstStarted.complete();
        return firstResult.future;
      }
      return newestResult.future;
    }

    String? currentUserId() => 'user-1';

    final oldResult = refreshProfileSetupStatusForTests(
      currentUserId: currentUserId,
      fetchStatus: fetchStatus,
    );
    await firstStarted.future;

    final newResult = refreshProfileSetupStatusForTests(
      currentUserId: currentUserId,
      fetchStatus: fetchStatus,
      force: true,
    );
    newestResult.complete(false);
    expect(await newResult, isFalse);

    // This older response would require setup if it were allowed to win.
    firstResult.complete(true);
    expect(
      await oldResult,
      isFalse,
      reason: 'the superseded caller must follow the newest result',
    );
    expect(profileSetupRequired.value, isFalse);
  });
}
