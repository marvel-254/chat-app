import 'package:bro_chat/posts/widgets/reactions/reaction_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Wraps [ReactionButton] in a minimal app and drives it: open the selector
/// via the pill, pick Love, and capture optimistic (onChanged) and reconciled
/// (onSettled) emissions. [setter] stands in for Supabase so the rollback and
/// reconciliation paths are testable without a network.
Future<({String? emoji, int count, String? settledEmoji, int settledCount})>
    tapLoveAndCapture(
  WidgetTester tester, {
  required String postId,
  String? initial,
  required int count,
  required Future<String?> Function(String, String?) setter,
}) async {
  String? firstEmoji; // optimistic (first onChanged before settle)
  int firstCount = -1;
  String? settledEmoji;
  int settledCount = -1;

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: ReactionButton(
            postId: postId,
            initial: initial,
            count: count,
            setReaction: setter,
            onChanged: (emoji, c) {
              if (firstEmoji == null) {
                firstEmoji = emoji;
                firstCount = c;
              }
            },
            onSettled: (emoji, c) {
              settledEmoji = emoji;
              settledCount = c;
            },
            onOpenSelector: () {},
          ),
        ),
      ),
    ),
  );
  await tester.pump();

  final tooltip = initial == null ? 'React' : 'Tap to remove';
  await tester.tap(find.byTooltip(tooltip));
  await tester.pumpAndSettle();
  // The selector shows one glyph per emoji; Love is unique in it.
  await tester.tap(find.text('❤️'));
  await tester.pump(); // optimistic frame before the await resolves
  await tester.pumpAndSettle();

  return (
    emoji: firstEmoji,
    count: firstCount,
    settledEmoji: settledEmoji,
    settledCount: settledCount,
  );
}

void main() {
  testWidgets('optimistically adds Love, then reconciles with server truth',
      (tester) async {
    final r = await tapLoveAndCapture(
      tester,
      postId: 'p1',
      initial: null,
      count: 3,
      setter: (postId, emoji) async => emoji, // server confirms Love
    );

    // Optimistic emission fired before the setter resolved.
    expect(r.emoji, '❤️');
    expect(r.count, 4); // 3 + 1
    // Reconciled emission matches (server returned the same emoji).
    expect(r.settledEmoji, '❤️');
    expect(r.settledCount, 4);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rolls back to the prior state when the server rejects',
      (tester) async {
    final r = await tapLoveAndCapture(
      tester,
      postId: 'p1',
      initial: null,
      count: 3,
      setter: (postId, emoji) async => throw StateError('boom'),
    );

    // Optimistic increment happened first...
    expect(r.emoji, '❤️');
    expect(r.count, 4);
    // ...then rolled back to the pre-reaction state on the settled emission.
    expect(r.settledEmoji, isNull);
    expect(r.settledCount, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('removing an active Love decrements the count',
      (tester) async {
    String? settledEmoji;
    int settledCount = -1;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Center(
              child: ReactionButton(
                postId: 'p1',
                initial: '❤️',
                count: 2,
                setReaction: (postId, emoji) async => emoji,
                onSettled: (emoji, c) {
                  settledEmoji = emoji;
                  settledCount = c;
                },
                onChanged: (emoji, c) {},
                onOpenSelector: () {},
              ),
            ),
          ),
        ),
      ),
    );
    // Active: tooltip is 'Tap to remove'; tapping removes.
    await tester.tap(find.byTooltip('Tap to remove'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(settledEmoji, isNull);
    expect(settledCount, 1); // 2 - 1
  });

  testWidgets('a null server response does not leave an optimistic add',
      (tester) async {
    final r = await tapLoveAndCapture(
      tester,
      postId: 'p1',
      initial: null,
      count: 3,
      setter: (postId, emoji) async => null,
    );

    expect(r.emoji, '❤️');
    expect(r.count, 4);
    expect(r.settledEmoji, isNull);
    expect(r.settledCount, 3);
    expect(tester.takeException(), isNull);
  });
}
