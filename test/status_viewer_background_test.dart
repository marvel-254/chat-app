import 'package:bro_chat/models/profile.dart';
import 'package:bro_chat/screens/status_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('text status renders the persisted background color',
      (tester) async {
    final now = DateTime.now();
    await tester.pumpWidget(MaterialApp(
      home: StatusViewerScreen(
        userId: 'peer',
        currentUserId: () => 'me',
        loadStatuses: () async => [
          StatusPost(
            id: 'styled',
            userId: 'peer',
            content: 'Styled status',
            createdAt: now,
            expiresAt: now.add(const Duration(hours: 48)),
            backgroundStyle: 'solid',
            backgroundColor: '#7C3AED',
          ),
        ],
        recordView: (_) async {},
      ),
    ));
    await tester.pump();
    await tester.pump();

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).color ==
                const Color(0xFF7C3AED),
      ),
      findsWidgets,
    );
    expect(find.text('Styled status'), findsOneWidget);
  });
}
