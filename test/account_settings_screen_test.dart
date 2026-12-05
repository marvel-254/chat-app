import 'package:bro_chat/models/profile.dart';
import 'package:bro_chat/services/supabase.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Result sealed class', () {
    test('Ok value returns the wrapped value', () {
      final result = Ok<int>(42);
      expect(result.value, 42);
      expect(result.isOk, isTrue);
      expect(result.isErr, isFalse);
      expect(result.error, isNull);
    });

    test('Err value throws the wrapped error', () {
      final error = Exception('test error');
      final result = Err<int>(error);
      expect(() => result.value, throwsA(isA<Exception>()));
      expect(result.isOk, isFalse);
      expect(result.isErr, isTrue);
      expect(result.error, error);
    });

    test('Ok equality works', () {
      final a = Ok<int>(42);
      final b = Ok<int>(42);
      final c = Ok<int>(24);
      expect(a, equals(b));
      expect(a, isNot(equals(c)));
    });

    test('Err equality works', () {
      final error = Exception('test');
      final a = Err<int>(error);
      final b = Err<int>(error);
      final c = Err<int>(Exception('different'));
      expect(a, equals(b));
      expect(a, isNot(equals(c)));
    });

    test('valueOrNull returns value for Ok and null for Err', () {
      final okResult = Ok<int>(42);
      final errResult = Err<int>(Exception('test'));
      expect(okResult.valueOrNull, 42);
      expect(errResult.valueOrNull, isNull);
    });

    test('toString produces readable output', () {
      final okResult = Ok<int>(42);
      final errResult = Err<String>(Exception('test error'));
      expect(okResult.toString(), 'Ok(42)');
      expect(errResult.toString(), contains('Err'));
    });
  });

  group('Profile not found handling', () {
    test('Profile.fromJson returns null avatarConfig when absent', () {
      final profile = Profile.fromJson({
        'id': 'user-1',
        'username': 'testuser',
        'created_at': '2026-01-01T00:00:00.000Z',
        'updated_at': '2026-01-01T00:00:00.000Z',
      });
      expect(profile.avatarConfig, isNull);
    });
  });
}
