import 'dart:async';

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

BroPost _postWithCount(int count) => BroPost(
      id: 'p1',
      userId: 'u2',
      author: const PostAuthor(id: 'u2', username: 'user_u2'),
      media: const [],
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
      commentCount: count,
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
    ValueChanged<String>? onProfile,
    Future<BroPost?> Function(String postId)? fetchPost}) async {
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
          fetchPost: fetchPost,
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

  testWidgets('retry reuses the operation id for the same draft', (tester) async {
    final attempts = <String?>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CommentsSheet(
          postId: 'p1',
          currentUserId: 'u1',
          initialCount: 0,
          loadPage: (_, {limit = 30, before, beforeId}) async =>
              PostCommentsPage(comments: const [], hasMore: false),
          submitCommentWithClientId: ({
            required postId,
            required content,
            parentId,
            clientId,
          }) async {
            attempts.add(clientId);
            if (attempts.length == 1) {
              throw StateError('response lost');
            }
            return _comment(id: 'c2', content: content, userId: 'u1');
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Safe retry');
    await tester.tap(find.byTooltip('Post comment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(attempts, hasLength(2));
    expect(attempts[0], isNotNull);
    expect(attempts[1], attempts[0]);
    expect(find.text('Safe retry'), findsOneWidget);
    expect(find.text('1 comments'), findsOneWidget);
  });

  testWidgets('changing a failed draft creates a fresh operation id',
      (tester) async {
    final attempts = <String?>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CommentsSheet(
          postId: 'p1',
          currentUserId: 'u1',
          initialCount: 0,
          loadPage: (_, {limit = 30, before, beforeId}) async =>
              PostCommentsPage(comments: const [], hasMore: false),
          submitCommentWithClientId: ({
            required postId,
            required content,
            parentId,
            clientId,
          }) async {
            attempts.add(clientId);
            throw StateError('failed');
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'First draft');
    await tester.tap(find.byTooltip('Post comment'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Corrected draft');
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(attempts, hasLength(2));
    expect(attempts[0], isNotNull);
    expect(attempts[1], isNotNull);
    expect(attempts[1], isNot(attempts[0]));
  });

  testWidgets('delete refreshes the total when replies were not loaded',
      (tester) async {
    int? count;
    await _pump(
      tester,
      comments: [_comment(id: 'c1', content: 'First comment', userId: 'u1')],
      onCount: (c) => count = c,
      fetchPost: (_) async => _postWithCount(7),
      submit: ({required postId, required content, parentId}) async =>
          throw UnimplementedError(),
    );

    await tester.tap(find.text('Delete').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();

    expect(count, 7);
    expect(find.text('First comment'), findsNothing);
  });

  testWidgets('stale submit cannot append to a newly opened post',
      (tester) async {
    final pending = Completer<PostComment>();
    Future<PostCommentsPage> loadPage(String postId,
            {int limit = 30, DateTime? before, String? beforeId}) async =>
        PostCommentsPage(
          comments: postId == 'p1'
              ? [_comment(id: 'c1', content: 'First comment')]
              : const [],
          hasMore: false,
        );
    Future<PostComment> submit({
      required String postId,
      required String content,
      String? parentId,
    }) =>
        pending.future;
    Widget sheet(String postId, int initialCount) => MaterialApp(
          home: Scaffold(
            body: CommentsSheet(
              postId: postId,
              initialCount: initialCount,
              currentUserId: 'u1',
              loadPage: loadPage,
              submitComment: submit,
            ),
          ),
        );

    await tester.pumpWidget(sheet('p1', 1));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Stale comment');
    await tester.tap(find.byTooltip('Post comment'));
    await tester.pump();
    await tester.pumpWidget(sheet('p2', 0));
    await tester.pumpAndSettle();

    pending.complete(
        _comment(id: 'c2', content: 'Stale comment', userId: 'u1'));
    await tester.pumpAndSettle();

    expect(find.text('Stale comment'), findsNothing);
    expect(find.text('0 comments'), findsOneWidget);
    expect(tester.takeException(), isNull);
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
