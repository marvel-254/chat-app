import 'package:bro_chat/models/post.dart';
import 'package:bro_chat/posts/screens/comments_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PostComment _comment({
  required String id,
  required String content,
  String? parentId,
  String userId = 'u2',
}) =>
    PostComment(
      id: id,
      postId: 'p1',
      userId: userId,
      parentId: parentId,
      content: content,
      createdAt: DateTime.now().subtract(Duration(minutes: 10 - int.tryParse(id.replaceAll('c', ''))!)),
      username: 'user_$userId',
      displayName: 'User $userId',
    );

Future<void> _pump(WidgetTester tester,
    {required List<PostComment> comments,
    required Future<PostComment> Function({
      required String postId,
      required String content,
      String? parentId,
    }) submit,
    Future<PostCommentsPage> Function(String postId,
            {int limit, DateTime? before, String? beforeId})?
        loadPage,
    ValueChanged<int>? onCount,
    ValueChanged<String>? onProfile}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: CommentsSheet(
          postId: 'p1',
          initialCount: comments.length,
          currentUserId: 'u1',
          postOwnerId: 'u1',
          loadPage: loadPage ??
              (_, {limit = 30, before, beforeId}) async =>
                  PostCommentsPage(comments: comments, hasMore: false),
          submitComment: submit,
          editComment: (id, content) async =>
              _comment(id: id, content: content, userId: 'u1'),
          deleteComment: (_) async {},
          reactComment: (_, emoji) async => emoji,
          onCommentCountChanged: onCount,
          onOpenProfile: onProfile,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('threads replies under their parent with reply context',
      (tester) async {
    await _pump(tester, comments: [
      _comment(id: 'c1', content: 'First comment'),
      _comment(id: 'c2', content: 'A reply', parentId: 'c1', userId: 'u2'),
    ], submit: ({required String content, String? parentId, required String postId}) async => throw UnimplementedError());

    expect(find.text('First comment'), findsOneWidget);
    expect(find.text('A reply'), findsOneWidget);
    expect(find.textContaining('↳ User u2'), findsOneWidget);
  });

  testWidgets('submitting a reply uses parentId and updates count',
      (tester) async {
    String? capturedParent;
    int? count;
    await _pump(
      tester,
      comments: [_comment(id: 'c1', content: 'First comment')],
      onCount: (c) => count = c,
      submit: ({required postId, required content, parentId}) async {
        capturedParent = parentId;
        return _comment(
            id: 'c2', content: content, parentId: parentId, userId: 'u1');
      },
    );
    await tester.tap(find.text('Reply').first);
    await tester.enterText(find.byType(TextField), 'Nice one!');
    await tester.tap(find.byTooltip('Post comment'));
    await tester.pumpAndSettle();

    expect(capturedParent, 'c1');
    expect(find.text('Nice one!'), findsOneWidget);
    expect(count, 2);
  });

  testWidgets('author avatar tap opens profile', (tester) async {
    String? opened;
    await _pump(
      tester,
      comments: [_comment(id: 'c1', content: 'Hello')],
      onProfile: (id) => opened = id,
      submit: ({required postId, required content, parentId}) async =>
          throw UnimplementedError(),
    );
    await tester.tap(find.text('User u2'));
    expect(opened, 'u2');
  });
}
