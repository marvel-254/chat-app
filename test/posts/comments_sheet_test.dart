import 'package:bro_chat/models/post.dart';
import 'package:bro_chat/posts/screens/comments_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PostComment _comment({
  required String id,
  required String content,
  String userId = 'u1',
  DateTime? createdAt,
}) =>
    PostComment(
      id: id,
      postId: 'p1',
      userId: userId,
      content: content,
      createdAt: createdAt ?? DateTime.now(),
      username: 'user_$userId',
      displayName: 'User $userId',
    );

Future<void> pumpSheet(
  WidgetTester tester, {
  required List<PostComment> existing,
  required Future<PostComment> Function({
    required String postId,
    required String content,
    String? parentId,
  }) submit,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (ctx) => CommentsSheet(
                postId: 'p1',
                initialCount: existing.length,
                currentUserId: 'u1',
                loadComments: (postId, {int limit = 50}) async => existing,
                submitComment: submit,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('submits a comment optimistically and shows it',
      (tester) async {
    final submitted = <String>[];
    await pumpSheet(
      tester,
      existing: [_comment(id: 'c1', content: 'hi')],
      submit: ({required String postId, required String content, String? parentId}) async {
        submitted.add(content);
        // Simulate a small delay to observe the optimistic window.
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return _comment(id: 'c2', content: content, userId: 'u1');
      },
    );

    await tester.enterText(find.byType(TextField), 'nice photo');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump(); // optimistic
    expect(submitted, contains('nice photo'));
    await tester.pumpAndSettle();
    // The comment renders in the thread (composer is cleared after send).
    expect(find.text('nice photo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rolls back the composer text when the submit fails',
      (tester) async {
    await pumpSheet(
      tester,
      existing: const [],
      submit: ({required String postId, required String content, String? parentId}) async =>
          throw StateError('boom'),
    );

    await tester.enterText(find.byType(TextField), 'try again');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    // Composer text restored for retry (EditableText holds the controller value).
    final edited = find.byType(EditableText);
    expect(edited, findsOneWidget);
    final editable = tester.widget<EditableText>(edited.first);
    expect(editable.controller.text, 'try again');
    // Error surfaced with a Retry affordance (friendly copy helper returns
    // the softened message — here the injected StateError surfaces as 'boom').
    expect(find.text('Retry'), findsOneWidget);
    expect(find.textContaining('boom'), findsOneWidget);
    expect(find.textContaining('Couldn'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
