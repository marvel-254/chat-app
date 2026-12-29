import 'package:bro_chat/screens/auth/widgets/bro_boot_surface.dart';
import 'package:bro_chat/ui/states.dart';
import 'package:bro_chat/widgets/premium_loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('AppLoader keeps its status and branded artwork',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: AppLoader(label: 'Loading conversations'),
      ),
    );

    expect(find.text('Loading conversations'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the startup loader remains readable with reduced motion',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(800, 600),
            disableAnimations: true,
          ),
          child: BroBootSurface(),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Getting everything ready'), findsOneWidget);
    expect(find.text('Your people, closer.'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the shared loader exposes a live status label', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: PremiumLoader(label: 'Restoring your session'),
      ),
    );

    expect(
      find.bySemanticsLabel('Restoring your session'),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
