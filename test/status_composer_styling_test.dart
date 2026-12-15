import 'package:bro_chat/screens/status_composer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpComposer(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(home: StatusComposerScreen()),
    );
    await tester.pumpAndSettle();
  }

  BoxDecoration previewDecoration(WidgetTester tester) {
    final box = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('status-preview-background')),
    );
    return box.decoration as BoxDecoration;
  }

  testWidgets('selecting a background preset previews that color',
      (tester) async {
    await pumpComposer(tester);
    expect(previewDecoration(tester).color, isNull);

    await tester.tap(find.byKey(const ValueKey('status-bg-#7C3AED')));
    await tester.pump();

    expect(previewDecoration(tester).color, const Color(0xFF7C3AED));
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping the selected preset clears the background color',
      (tester) async {
    await pumpComposer(tester);

    await tester.tap(find.byKey(const ValueKey('status-bg-#7C3AED')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('status-bg-#7C3AED')));
    await tester.pump();

    expect(previewDecoration(tester).color, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('gradient style with a preset previews a gradient',
      (tester) async {
    await pumpComposer(tester);

    await tester.tap(find.byTooltip('Background style'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gradient'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('status-bg-#0EA5E9')));
    await tester.pump();

    final decoration = previewDecoration(tester);
    expect(decoration.color, isNull);
    expect(decoration.gradient, isNotNull);
    expect(tester.takeException(), isNull);
  });
}
