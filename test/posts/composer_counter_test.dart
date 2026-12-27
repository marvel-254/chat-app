import 'package:bro_chat/models/post.dart';
import 'package:bro_chat/posts/screens/post_composer_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('composer shows the remaining caption characters', (tester) async {
    final post = BroPost(
      id: 'p1',
      userId: 'u1',
      author: const PostAuthor(id: 'u1', username: 'alice'),
      media: const [],
      caption: 'hello',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    await tester.pumpWidget(
      MaterialApp(home: PostComposerScreen(editPost: post)),
    );
    await tester.pump();

    expect(find.text('2195'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
