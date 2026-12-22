import 'package:bro_chat/services/social_connections.dart';
import 'package:bro_chat/widgets/follow_button.dart';
import 'package:bro_chat/widgets/social_sections.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

MutualConnection _mutual(String id, String username,
        {bool isFollower = false, bool isFollowing = true}) =>
    MutualConnection.fromJson({
      'id': id,
      'username': username,
      'display_name': username,
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-01-01T00:00:00Z',
      'is_follower': isFollower,
      'is_following': isFollowing,
    });

SharedGroup _group(String id, String name) => SharedGroup.fromJson({
      'id': id,
      'name': name,
      'description': 'A shared private group',
      'member_count': 4,
    });

Widget _wrap(Widget child) => MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

void main() {
  group('FollowButton', () {
    testWidgets('uses the authoritative result and reports transitions',
        (tester) async {
      final calls = <bool>[];
      final transitions = <String>[];
      Future<FollowState> setter(String userId, bool follow) async {
        calls.add(follow);
        return follow ? FollowState.requested : FollowState.none;
      }

      await tester.pumpWidget(_wrap(FollowButton(
        userId: 'u1',
        initialState: FollowState.none,
        setFollow: setter,
        onChanged: (before, after) =>
            transitions.add('${before.name}->${after.name}'),
      )));
      expect(find.text('Follow'), findsOneWidget);

      await tester.tap(find.byType(FollowButton));
      await tester.pumpAndSettle();

      expect(calls, [true]);
      expect(find.text('Requested'), findsOneWidget);
      expect(transitions, ['none->requested']);
    });

    testWidgets('reverts when the request fails', (tester) async {
      Future<FollowState> failing(String userId, bool follow) async {
        throw StateError('offline');
      }

      await tester.pumpWidget(_wrap(FollowButton(
        userId: 'u2',
        initialState: FollowState.following,
        setFollow: failing,
      )));
      expect(find.text('Following'), findsOneWidget);

      await tester.tap(find.byType(FollowButton));
      await tester.pumpAndSettle();

      expect(find.text('Following'), findsOneWidget);
    });
  });

  group('MutualConnectionsSection', () {
    testWidgets('shows count and opens the expandable list', (tester) async {
      final opened = <String>[];
      await tester.pumpWidget(_wrap(MutualConnectionsSection(
        connections: [
          _mutual('u1', 'ada', isFollower: true, isFollowing: false),
          _mutual('u2', 'grace'),
        ],
        totalCount: 2,
        onOpenProfile: opened.add,
      )));

      expect(find.text('Mutual connections'), findsOneWidget);
      expect(find.text('2 people you both follow'), findsOneWidget);
      expect(find.text('View all'), findsOneWidget);

      await tester.tap(find.text('View all'));
      await tester.pumpAndSettle();

      expect(find.text('@ada'), findsOneWidget);
      expect(find.text('Follows you'), findsOneWidget);

      await tester.tap(find.text('@ada'));
      await tester.pumpAndSettle();
      expect(opened, ['u1']);
    });
  });

  group('SharedGroupsSection', () {
    testWidgets('renders privacy-safe group cards and opens them',
        (tester) async {
      final opened = <String>[];
      await tester.pumpWidget(_wrap(SharedGroupsSection(
        groups: [_group('g1', 'Design crew')],
        totalCount: 1,
        onOpenGroup: (group) => opened.add(group.id),
      )));

      expect(find.text('Shared groups'), findsOneWidget);
      expect(find.text('Design crew'), findsOneWidget);
      expect(find.text('A shared private group'), findsOneWidget);
      expect(find.text('4 members'), findsOneWidget);

      await tester.tap(find.text('Design crew'));
      await tester.pumpAndSettle();
      expect(opened, ['g1']);
    });
  });
}
