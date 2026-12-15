import 'package:bro_chat/screens/status_composer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/mock_audio_plugin.dart';

double _contrastWithWhite(Color bg) =>
    (Colors.white.computeLuminance() + 0.05) / (bg.computeLuminance() + 0.05);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(mockAudioPlugin);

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

    final swatch = find.byKey(const ValueKey('status-bg-#7C3AED'));
    expect(tester.widget(swatch), isA<InkWell>());
    expect(tester.getSize(swatch).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(swatch).height, greaterThanOrEqualTo(48));

    await tester.tap(swatch);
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

  testWidgets('gradient style with a preset previews exact gradient colors',
      (tester) async {
    await pumpComposer(tester);

    await tester.tap(find.byTooltip('Background style'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gradient'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('status-bg-#0369A1')));
    await tester.pump();

    final decoration = previewDecoration(tester);
    expect(decoration.color, isNull);
    expect(decoration.gradient, isA<LinearGradient>());
    final gradient = decoration.gradient! as LinearGradient;
    expect(gradient.colors, [
      const Color(0xFF0369A1),
      const Color(0xFF0369A1).withValues(alpha: 0.6),
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('none style hides presets and clears the selected color',
      (tester) async {
    await pumpComposer(tester);

    await tester.tap(find.byKey(const ValueKey('status-bg-#7C3AED')));
    await tester.pump();
    expect(previewDecoration(tester).color, const Color(0xFF7C3AED));

    await tester.tap(find.byTooltip('Background style'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('None'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('status-bg-#7C3AED')), findsNothing);
    expect(previewDecoration(tester).color, isNull);

    await tester.tap(find.byTooltip('Background style'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Solid'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('status-bg-#7C3AED')), findsOneWidget);
    expect(previewDecoration(tester).color, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('all background presets meet WCAG AA contrast with white text',
      (tester) async {
    await pumpComposer(tester);

    const presets = [
      '#1E1E1E',
      '#7C3AED',
      '#DB2777',
      '#C2410C',
      '#0369A1',
      '#15803D',
    ];
    for (final hex in presets) {
      await tester.tap(find.byKey(ValueKey('status-bg-$hex')));
      await tester.pump();
      final bg = previewDecoration(tester).color!;
      expect(
        _contrastWithWhite(bg),
        greaterThanOrEqualTo(4.5),
        reason: '$hex contrast with white text should be >= 4.5:1',
      );
    }
  });

  test('statusStylePayload persists background only for styled text statuses',
      () {
    expect(
      statusStylePayload(
        backgroundStyle: 'solid',
        backgroundColor: '#7C3AED',
        hasPhoto: false,
      ),
      (backgroundStyle: 'solid', backgroundColor: '#7C3AED'),
    );
    expect(
      statusStylePayload(
        backgroundStyle: 'gradient',
        backgroundColor: '#0369A1',
        hasPhoto: false,
      ),
      (backgroundStyle: 'gradient', backgroundColor: '#0369A1'),
    );
    expect(
      statusStylePayload(
        backgroundStyle: 'none',
        backgroundColor: '#7C3AED',
        hasPhoto: false,
      ),
      (backgroundStyle: null, backgroundColor: null),
    );
    expect(
      statusStylePayload(
        backgroundStyle: 'solid',
        backgroundColor: '#7C3AED',
        hasPhoto: true,
      ),
      (backgroundStyle: 'solid', backgroundColor: null),
    );
  });
}
