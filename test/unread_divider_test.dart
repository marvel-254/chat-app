import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bro_chat/chat/widgets.dart';
import 'package:bro_chat/theme/app_colors.dart';
import 'package:bro_chat/models/profile.dart';

Message message(
  String id, {
  required String senderId,
  DateTime? readAt,
}) {
  return Message(
    id: id,
    conversationId: 'conversation-1',
    senderId: senderId,
    content: 'Hello',
    createdAt: DateTime.parse('2026-01-01T00:00:00Z'),
    readAt: readAt,
  );
}

void main() {
  test('finds first unread inbound message', () {
    final messages = [
      message('read', senderId: 'peer', readAt: DateTime.now()),
      message('mine', senderId: 'me'),
      message('first-unread', senderId: 'peer'),
      message('later-unread', senderId: 'peer'),
    ];

    expect(
      firstUnreadInboundMessageId(messages, 'me'),
      'first-unread',
    );
  });

  test('returns null when every inbound message was read', () {
    final messages = [
      message('read', senderId: 'peer', readAt: DateTime.now()),
      message('mine', senderId: 'me'),
    ];

    expect(firstUnreadInboundMessageId(messages, 'me'), isNull);
  });

  testWidgets('renders the unread divider label', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: UnreadDivider()));

    expect(find.text('NEW MESSAGES'), findsOneWidget);
  });

  testWidgets('unread divider follows the theme accent, not hardcoded volt',
      (tester) async {
    // A pink accent theme. If the divider ever reverts to the hardcoded volt
    // palette this test fails, locking in the token consolidation.
    final theme = ThemeData(
      colorScheme: const ColorScheme.dark(
        primary: Color(0xFFFF5CA8),
        onPrimary: Colors.black,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(theme: theme, home: const UnreadDivider()),
    );

    final text = tester.widget<Text>(find.text('NEW MESSAGES'));
    expect(text.style?.color, const Color(0xFFFF5CA8));
  });

  testWidgets('componentRadius resolves the active card radius token',
      (tester) async {
    final theme = ThemeData(
      cardTheme: CardThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Builder(
          builder: (context) => Text(
            'r=${componentRadius(context)}',
          ),
        ),
      ),
    );

    expect(find.text('r=24.0'), findsOneWidget);
  });
}
