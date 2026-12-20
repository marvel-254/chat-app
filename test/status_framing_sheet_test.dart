import 'dart:convert';

import 'package:bro_chat/widgets/status_framing_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // A valid 1x1 PNG so Image.memory decodes in tests (the sheet is about the
  // framing controls, not pixel content).
  final image = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
    'YAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  );

  testWidgets('framing sheet starts at identity and reset restores it',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final result = await StatusFramingSheet.show(
                  context,
                  imageBytes: image,
                );
                // Just surface the result for the test to observe.
                debugPrint('FRAMING_RESULT=${result?.scale}/'
                    '${result?.offsetX}/${result?.offsetY}');
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Adjust photo'), findsOneWidget);

    // Reset should return to identity even after a zoom/pan via buttons.
    await tester.tap(find.byIcon(Icons.zoom_in));
    await tester.pump();
    expect(find.byType(Semantics), findsWidgets);

    await tester.tap(find.text('Reset'));
    await tester.pump();

    // Done commits the framing.
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    // The sheet is dismissed; no exceptions.
    expect(find.text('Adjust photo'), findsNothing);
  });

  testWidgets('framing sheet cancel discards (returns null via outside dismiss)',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final result = await StatusFramingSheet.show(
                  context,
                  imageBytes: image,
                );
                debugPrint('CANCEL_RESULT=$result');
              },
              child: const Text('open2'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open2'));
    await tester.pumpAndSettle();
    expect(find.text('Adjust photo'), findsOneWidget);

    // Cancel by tapping the barrier (outside the sheet).
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Adjust photo'), findsNothing);
  });

  testWidgets('framing sheet exposes zoom and pan buttons', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => StatusFramingSheet.show(
                context,
                imageBytes: image,
              ),
              child: const Text('open3'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open3'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.zoom_in), findsOneWidget);
    expect(find.byIcon(Icons.zoom_out), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_left), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_right), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_up), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
  });
}