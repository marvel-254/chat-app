import 'package:bro_chat/widgets/bro_glass_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('conversation cards keep translucent fill without per-row blur',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: BroGlassStyles.conversationCard(
          backgroundColor: Colors.black,
          child: const Text('conversation'),
        ),
      ),
    );

    expect(find.byType(BackdropFilter), findsNothing);
    final decorations = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .where((decoration) => decoration.color != null);
    expect(decorations, hasLength(1));
    expect(decorations.single.color!.a, closeTo(0.72, 0.001));
  });

  testWidgets('chrome glass still uses its bounded backdrop filter',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: BroGlassSurface(
          blurSigma: 18,
          child: Text('dock'),
        ),
      ),
    );

    expect(find.byType(BackdropFilter), findsOneWidget);
  });
}
