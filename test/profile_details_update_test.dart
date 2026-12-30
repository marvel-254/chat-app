import 'package:bro_chat/models/profile.dart';
import 'package:bro_chat/models/profile_details_update.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const updatedAt = '2026-12-09T00:00:00.000Z';
  final timestamp = DateTime.utc(2026, 12, 9);

  test('profile edit updates the about field without touching privacy settings',
      () {
    final update = profileDetailsUpdatePayload(
      updatedAt: timestamp,
      about: '  Hello  ',
    );

    expect(update, {'updated_at': updatedAt, 'about': 'Hello'});
  });

  test('privacy edit leaves about and chat expiry unchanged', () {
    final update = profileDetailsUpdatePayload(
      updatedAt: timestamp,
      photoVisibility: 'contacts',
      statusVisibility: 'nobody',
      aboutVisibility: 'everyone',
      readReceiptsEnabled: false,
    );

    expect(update, {
      'updated_at': updatedAt,
      'photo_visibility': 'contacts',
      'status_visibility': 'nobody',
      'about_visibility': 'everyone',
      'read_receipts_enabled': false,
    });
  });

  test('chat settings explicitly clear the default message timer as zero',
      () {
    final update = profileDetailsUpdatePayload(
      updatedAt: timestamp,
      clearDefaultMessageExpiry: true,
    );

    expect(update, {
      'updated_at': updatedAt,
      'default_message_expiry': '0 seconds',
    });
  });

  test('chat settings explicitly clear the auto-lock timer as zero', () {
    final update = profileDetailsUpdatePayload(
      updatedAt: timestamp,
      clearAutoLockTimer: true,
    );

    expect(update, {
      'updated_at': updatedAt,
      'auto_lock_timer': '0 seconds',
    });
  });

  test('cleared timers stay Off after a profile reload', () {
    final update = profileDetailsUpdatePayload(
      updatedAt: timestamp,
      clearDefaultMessageExpiry: true,
      clearAutoLockTimer: true,
    );
    final profile = Profile.fromJson({
      'id': 'user-1',
      'username': 'testuser',
      'created_at': '2026-12-09T00:00:00.000Z',
      'updated_at': '2026-12-09T00:00:00.000Z',
      'default_message_expiry': update['default_message_expiry'],
      'auto_lock_timer': update['auto_lock_timer'],
    });

    expect(profile.defaultMessageExpiry, isNull);
    expect(profile.autoLockTimer, isNull);
  });

  test('omitted timer fields are not explicit clears', () {
    final update = profileDetailsUpdatePayload(
      updatedAt: timestamp,
      about: 'Keep the existing timers',
    );

    expect(update.containsKey('default_message_expiry'), isFalse);
    expect(update.containsKey('auto_lock_timer'), isFalse);
  });

  test('chat settings encode a selected message timer', () {
    final update = profileDetailsUpdatePayload(
      updatedAt: timestamp,
      defaultMessageExpiry: const Duration(days: 7),
    );

    expect(update, {
      'updated_at': updatedAt,
      'default_message_expiry': '604800 seconds',
    });
  });
}
