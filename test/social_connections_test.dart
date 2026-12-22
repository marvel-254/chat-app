import 'package:bro_chat/services/social_connections.dart';
import 'package:flutter_test/flutter_test.dart';

typedef ProfileJson = Map<String, dynamic>;

ProfileJson profile(String id, String username) => {
      'id': id,
      'username': username,
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-01-01T00:00:00Z',
    };

void main() {
  group('FollowState', () {
    test('parses authoritative server values', () {
      expect(FollowState.parse('following'), FollowState.following);
      expect(FollowState.parse('requested'), FollowState.requested);
      expect(FollowState.parse('none'), FollowState.none);
      expect(FollowState.parse(null), FollowState.unknown);
      expect(FollowState.parse('something else'), FollowState.unknown);
    });

    test('exposes convenient predicates', () {
      expect(FollowState.following.isFollowing, isTrue);
      expect(FollowState.requested.isRequested, isTrue);
      expect(FollowState.none.isEmpty, isTrue);
      expect(FollowState.unknown.isEmpty, isFalse);
    });
  });

  group('labels', () {
    test('button reflects follow, request and follow-back states', () {
      expect(followButtonLabel(FollowState.none), 'Follow');
      expect(followButtonLabel(FollowState.none, followsYou: true),
          'Follow back');
      expect(followButtonLabel(FollowState.following), 'Following');
      expect(followButtonLabel(FollowState.requested), 'Requested');
      expect(followButtonLabel(FollowState.requested, followsYou: true),
          'Requested');
    });

    test('badge describes the relationship without leaking private data', () {
      expect(
        relationshipBadge(
            state: FollowState.following, followsOwner: true),
        'Mutual',
      );
      expect(
        relationshipBadge(state: FollowState.none, followsOwner: true),
        'Follows you',
      );
      expect(
        relationshipBadge(state: FollowState.requested, followsOwner: false),
        'Requested',
      );
      expect(
        relationshipBadge(state: FollowState.none, followsOwner: false),
        isNull,
      );
    });

    test('counts are compact and safe for failed lookups', () {
      expect(formatSocialCount(0), '0');
      expect(formatSocialCount(-1), '—');
      expect(formatSocialCount(999), '999');
      expect(formatSocialCount(1500), '1.5K');
      expect(formatSocialCount(2400000), '2.4M');
    });
  });

  group('models', () {
    test('mutual connection reads relationship flags from the RPC', () {
      final item = MutualConnection.fromJson({
        ...profile('u1', 'ada'),
        'is_follower': true,
        'is_following': true,
      });
      expect(item.profile.username, 'ada');
      expect(item.isFollower, isTrue);
      expect(item.isFollowing, isTrue);
      expect(item.badge, 'Mutual');
    });

    test('shared group defaults safely and labels member counts', () {
      final group = SharedGroup.fromJson({
        'id': 'g1',
        'name': 'Design crew',
        'member_count': 3,
      });
      expect(group.name, 'Design crew');
      expect(group.description, isNull);
      expect(group.myRole, 'member');
      expect(group.memberCountLabel, '3 members');
      expect(
        SharedGroup.fromJson({'id': 'g2', 'name': 'Solo', 'member_count': 1})
            .memberCountLabel,
        '1 member',
      );
    });
  });
}
