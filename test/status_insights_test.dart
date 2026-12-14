import 'package:bro_chat/models/profile.dart';
import 'package:bro_chat/screens/status/status_insights.dart';
import 'package:bro_chat/services/status/status_reactions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Profile _profile(String id, String name) => Profile(
      id: id,
      username: name.toLowerCase(),
      displayName: name,
      photoVisibility: 'everyone',
      statusVisibility: 'everyone',
      aboutVisibility: 'everyone',
      readReceiptsEnabled: true,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

Future<void> _pumpInsights(
  WidgetTester tester, {
  required String? currentUserId,
  String? ownerUserId,
  int viewCount = 0,
  List<Profile> viewers = const [],
  Map<String, List<StatusReaction>> reactions = const {},
}) async {
  await tester.pumpWidget(MaterialApp(
    home: StatusInsightsScreen(
      statusId: 's1',
      ownerUserId: ownerUserId,
      currentUserId: () => currentUserId,
      loadViewCount: (_) async => viewCount,
      loadViewers: (_) async => viewers,
      loadReactions: (_) async => reactions,
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the no-view state for an owner with zero views',
      (tester) async {
    await _pumpInsights(
      tester,
      currentUserId: 'me',
      ownerUserId: 'me',
    );

    expect(find.text('No views yet'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    expect(find.text('Viewers'), findsNothing);
  });

  testWidgets('owner sees the view count and viewer list', (tester) async {
    await _pumpInsights(
      tester,
      currentUserId: 'me',
      ownerUserId: 'me',
      viewCount: 2,
      viewers: [_profile('u1', 'Maya'), _profile('u2', 'Sam')],
    );

    expect(find.text('2'), findsOneWidget);
    expect(find.text('Maya'), findsOneWidget);
    expect(find.text('Sam'), findsOneWidget);
    expect(find.text('Viewers'), findsOneWidget);
  });

  testWidgets('non-owner is denied viewer identities', (tester) async {
    await _pumpInsights(
      tester,
      currentUserId: 'intruder',
      ownerUserId: 'me',
      viewCount: 5,
      viewers: [_profile('u1', 'Maya')],
    );

    expect(
        find.text('Only the status owner can see who viewed it.'),
        findsOneWidget);
    expect(find.text('Maya'), findsNothing);
    expect(find.text('Viewers'), findsNothing);
  });

  testWidgets('owner sees reaction totals grouped by emoji', (tester) async {
    await _pumpInsights(
      tester,
      currentUserId: 'me',
      ownerUserId: 'me',
      reactions: {
        '👍': [
          StatusReaction(
              statusId: 's1',
              userId: 'u1',
              emoji: '👍',
              createdAt: DateTime(2026)),
        ],
        '❤️': [
          StatusReaction(
              statusId: 's1',
              userId: 'u2',
              emoji: '❤️',
              createdAt: DateTime(2026)),
          StatusReaction(
              statusId: 's1',
              userId: 'u3',
              emoji: '❤️',
              createdAt: DateTime(2026)),
        ],
      },
    );

    expect(find.text('3 total'), findsOneWidget);
    expect(find.text('👍'), findsOneWidget);
    expect(find.text('❤️'), findsOneWidget);
    expect(find.text('1'), findsOneWidget); // count for 👍
    expect(find.text('2'), findsOneWidget); // count for ❤️
  });

  testWidgets('insights without a signed-in session shows an error state',
      (tester) async {
    await _pumpInsights(tester, currentUserId: null);

    expect(find.byIcon(Icons.refresh), findsOneWidget);
  });
}
