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

  test('chat settings can explicitly clear the default message timer', () {
    final update = profileDetailsUpdatePayload(
      updatedAt: timestamp,
      clearDefaultMessageExpiry: true,
    );

    expect(update, {
      'updated_at': updatedAt,
      'default_message_expiry': null,
    });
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
