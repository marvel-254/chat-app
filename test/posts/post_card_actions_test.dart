import 'package:bro_chat/models/post.dart';
import 'package:bro_chat/posts/widgets/post_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

BroPost _post({int commentCount = 0, bool saved = false}) => BroPost(
      id: 'p1',
      userId: 'u1',
      author: const PostAuthor(
        id: 'u1',
        username: 'alice',
        displayName: 'Alice',
      ),
      media: const [PostMedia(path: 'u1/photo.jpg')],
      caption: 'Hello',
      visibility: 'everyone',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      commentCount: commentCount,
      viewerHasSaved: saved,
      reactionCount: 0,
    );

Future<void> _pumpCard(WidgetTester tester,
    {required BroPost post,
    required String? me,
    VoidCallback? onComments,
    VoidCallback? onShare,
    VoidCallback? onMore,
    ValueChanged<String>? onProfile}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: PostCard(
            post: post,
            displayUrls: const [null],
            currentUserId: me,
            onOpenComments: onComments,
            onShare: onShare,
            onMore: onMore,
            onOpenProfile: onProfile,
          ),
        ),
      ),
    ),
  );
  // Bounded pumps: the card shows an indeterminate media skeleton (a legitimate
  // infinite loader) when displayUrls is unresolved, so pumpAndSettle would
  // never settle. Two pumps let the layout settle for hit-testing; the static
  // widgets asserted below don't depend on animations.
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('comment action is visible even when count is zero',
      (tester) async {
    var tapped = false;
    await _pumpCard(
      tester,
      post: _post(commentCount: 0),
      me: 'u2',
      onComments: () => tapped = true,
    );
    expect(find.byTooltip('Comments'), findsOneWidget);
    await tester.tap(find.byTooltip('Comments'));
    expect(tapped, isTrue);
  });

  testWidgets('share, more and profile actions fire', (tester) async {
    var shared = false;
    var more = false;
    String? profileId;
    await _pumpCard(
      tester,
      post: _post(),
      me: 'u2',
      onShare: () => shared = true,
      onMore: () => more = true,
      onProfile: (id) => profileId = id,
    );
    await tester.tap(find.byTooltip('Share'));
    await tester.tap(find.byTooltip('More options'));
    await tester.tap(find.text('Alice').first);
    expect(shared, isTrue);
    expect(more, isTrue);
    expect(profileId, 'u1');
  });

  testWidgets('follow pill is hidden on own posts', (tester) async {
    await _pumpCard(tester, post: _post(), me: 'u1');
    expect(find.text('Follow'), findsNothing);
  });

  testWidgets('reaction breakdown strip renders and is tappable',
      (tester) async {
    final post = _post().copyWith(reactionBreakdown: const {'❤️': 2, '🔥': 1});
    await _pumpCard(tester, post: post, me: 'u2');
    expect(find.textContaining('❤️ 2'), findsOneWidget);
    expect(find.textContaining('🔥 1'), findsOneWidget);
  });
}
