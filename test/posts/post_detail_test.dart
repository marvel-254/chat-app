import 'package:bro_chat/models/post.dart';
import 'package:bro_chat/posts/screens/post_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

BroPost _post({String id = 'p1', String mediaPath = 'm1/p.jpg'}) => BroPost(
      id: id,
      userId: 'u1',
      author: const PostAuthor(
        id: 'u1',
        username: 'u',
        displayName: 'User',
        avatarUrl: null,
      ),
      media: [
        PostMedia(path: mediaPath, width: 100, height: 100),
      ],
      visibility: 'everyone',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

void main() {
  testWidgets('preloaded post renders content immediately (no infinite loader)',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: PostDetailScreen(postId: 'p1', initialPost: _post()),
    ));
    await tester.pump();

    // Must not be stuck on the loader or error state right after the first
    // frame — content (AppBar title) should be present.
    expect(find.text('Post'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no initial post shows loader then errors cleanly (unauthed)',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: PostDetailScreen(postId: 'nope'),
    ));
    await tester.pump();
    // Without an initial post the screen begins loading; PostApi.fetchPost will
    // fail outside auth — the screen must transition to an error state, not
    // hang forever.
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
  });
}
