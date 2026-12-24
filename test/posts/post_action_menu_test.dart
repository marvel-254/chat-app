import 'package:bro_chat/models/post.dart';
import 'package:bro_chat/posts/widgets/post_action_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

BroPost _post({String ownerId = 'u1'}) => BroPost(
      id: 'p1',
      userId: ownerId,
      author: PostAuthor(id: ownerId, username: 'user_$ownerId'),
      media: const [PostMedia(path: 'u1/a.jpg')],
      visibility: 'everyone',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      reactionCount: 3,
      reactionBreakdown: const {'❤️': 3},
    );

Future<void> _pumpMenu(WidgetTester tester,
    {required BroPost post, String? me}) async {
  // Tall surface so the full (scrollable) action menu is laid out and its
  // items are discoverable by the finder.
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => PostActionMenu.show(context, post: post, currentUserId: me),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('viewer sees real sharing, save, moderation actions',
      (tester) async {
    await _pumpMenu(tester, post: _post(), me: 'u2');
    expect(find.text('Save post'), findsOneWidget);
    expect(find.text('Share to a chat'), findsOneWidget);
    expect(find.text('Copy post link'), findsOneWidget);
    expect(find.text('Share externally'), findsOneWidget);
    expect(find.text('See reactions (3)'), findsOneWidget);
    expect(find.text('Hide this post'), findsOneWidget);
    expect(find.text('Report post'), findsOneWidget);
    expect(find.text('Block user_u1'), findsOneWidget);
    expect(find.text('Edit post'), findsNothing);
    expect(find.text('Delete post'), findsNothing);
  });

  testWidgets('owner sees edit and delete, no self-moderation', (tester) async {
    await _pumpMenu(tester, post: _post(), me: 'u1');
    expect(find.text('Edit post'), findsOneWidget);
    expect(find.text('Delete post'), findsOneWidget);
    expect(find.text('Report post'), findsNothing);
    expect(find.text('Hide this post'), findsNothing);
  });
}
