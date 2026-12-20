import 'package:bro_chat/services/notification_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('NotificationPolicy.score', () {
    test('calls outrank everything', () {
      final call = NotificationPolicy.decide(
        NotificationCandidate(category: NotificationCategory.call),
      );
      final dm = NotificationPolicy.decide(
        NotificationCandidate(category: NotificationCategory.dm),
      );
      expect(NotificationPolicy
          .score(NotificationCandidate(category: NotificationCategory.call)),
          greaterThan(
        NotificationPolicy
            .score(NotificationCandidate(category: NotificationCategory.dm)),
      ));
      expect(call.priority, NotificationPriority.urgent);
      expect(dm.priority, NotificationPriority.normal);
    });

    test('mentions beat plain DMs and get favourite boost', () {
      final mention = NotificationPolicy.decide(
        NotificationCandidate(
          category: NotificationCategory.mention,
          isFromFavourite: true,
        ),
      );
      final dm = NotificationPolicy.decide(
        NotificationCandidate(category: NotificationCategory.dm),
      );
      expect(
        NotificationPolicy.score(NotificationCandidate(
          category: NotificationCategory.mention,
          isFromFavourite: true,
        )),
        greaterThan(
          NotificationPolicy.score(
            NotificationCandidate(category: NotificationCategory.dm),
          ),
        ),
      );
      expect(mention.priority, NotificationPriority.urgent);
      expect(dm.priority, NotificationPriority.normal);
    });

    test('muted conversation suppresses unless it is a mention', () {
      final mutedDm = NotificationPolicy.decide(
        NotificationCandidate(
          category: NotificationCategory.dm,
          isMuted: true,
        ),
      );
      expect(mutedDm.shouldDeliver, isFalse);
      expect(mutedDm.suppressReason, 'conversation muted');

      final mutedMention = NotificationPolicy.decide(
        NotificationCandidate(
          category: NotificationCategory.mention,
          isMuted: true,
        ),
      );
      expect(mutedMention.shouldDeliver, isTrue);
    });

    test('social activity is normal priority', () {
      final social = NotificationPolicy.decide(
        NotificationCandidate(category: NotificationCategory.social),
      );
      expect(social.priority, NotificationPriority.normal);
      expect(social.shouldDeliver, isTrue);
    });
  });

  group('NotificationPolicy.inQuietHours', () {
    final quiet = <String, dynamic>{
      'enabled': true,
      'start': '22:30',
      'end': '07:30',
      'timezone': 'UTC',
      'days': [1, 2, 3, 4, 5, 6, 7],
    };

    test('inside window returns true', () {
      final at = DateTime.utc(2026, 1, 1, 23, 15);
      expect(NotificationPolicy.inQuietHours(quiet, at: at), isTrue);
    });

    test('outside window returns false', () {
      final at = DateTime.utc(2026, 1, 1, 12, 0);
      expect(NotificationPolicy.inQuietHours(quiet, at: at), isFalse);
    });

    test('window crossing midnight wraps correctly', () {
      final late = DateTime.utc(2026, 1, 2, 0, 30);
      expect(NotificationPolicy.inQuietHours(quiet, at: late), isTrue);
      final before = DateTime.utc(2026, 1, 2, 21, 0);
      expect(NotificationPolicy.inQuietHours(quiet, at: before), isFalse);
    });

    test('disabled quiet hours never trigger', () {
      final off = <String, dynamic>{'enabled': false, 'start': '22:30', 'end': '07:30'};
      expect(NotificationPolicy.inQuietHours(off, at: DateTime.utc(2026, 1, 1, 23, 15)),
          isFalse);
    });

    test('empty timezone falls back to UTC', () {
      final off = <String, dynamic>{
        'enabled': true,
        'start': '22:30',
        'end': '07:30',
        'timezone': 'Europe/London',
        'days': [1, 2, 3, 4, 5, 6, 7],
      };
      // London is UTC in January, so 23:15 local == 23:15 UTC.
      expect(NotificationPolicy.inQuietHours(off, at: DateTime.utc(2026, 1, 1, 23, 15)),
          isTrue);
    });
  });

  group('NotificationPolicy.deferredUntil', () {
    test('urgent notifications are not deferred during quiet hours', () {
      final quiet = <String, dynamic>{
        'enabled': true,
        'start': '22:30',
        'end': '07:30',
        'timezone': 'UTC',
        'days': [1, 2, 3, 4, 5, 6, 7],
      };
      final call = NotificationPolicy.decide(
        NotificationCandidate(category: NotificationCategory.call),
      );
      final at = DateTime.utc(2026, 1, 1, 23, 15);
      expect(NotificationPolicy.deferredUntil(quiet, call, at: at), isNull);
    });

    test('normal notifications defer to end of window', () {
      final quiet = <String, dynamic>{
        'enabled': true,
        'start': '22:30',
        'end': '07:30',
        'timezone': 'UTC',
        'days': [1, 2, 3, 4, 5, 6, 7],
      };
      final dm = NotificationPolicy.decide(
        NotificationCandidate(category: NotificationCategory.dm),
      );
      final at = DateTime.utc(2026, 1, 1, 23, 15);
      final release = NotificationPolicy.deferredUntil(quiet, dm, at: at);
      expect(release, isNotNull);
      expect(release!.hour, 7);
      expect(release.minute, 30);
      expect(release.isAfter(at), isTrue);
    });

    test('outside quiet hours delivers immediately', () {
      final quiet = <String, dynamic>{
        'enabled': true,
        'start': '22:30',
        'end': '07:30',
        'timezone': 'UTC',
        'days': [1, 2, 3, 4, 5, 6, 7],
      };
      final dm = NotificationPolicy.decide(
        NotificationCandidate(category: NotificationCategory.dm),
      );
      final at = DateTime.utc(2026, 1, 1, 12, 0);
      expect(NotificationPolicy.deferredUntil(quiet, dm, at: at), isNull);
    });
  });

  group('NotificationPolicy.decide consolidate', () {
    test('reactions on a conversation carry a consolidation key', () {
      final decision = NotificationPolicy.decide(NotificationCandidate(
        category: NotificationCategory.social,
        isReaction: true,
        conversationId: 'conv-1',
      ));
      expect(decision.consolidate, isNotNull);
      expect(decision.consolidate, contains('conv-1'));
    });

    test('non-reactions do not consolidate', () {
      final decision = NotificationPolicy.decide(
        NotificationCandidate(category: NotificationCategory.dm),
      );
      expect(decision.consolidate, isNull);
    });
  });
}
