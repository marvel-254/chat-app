import 'package:bro_chat/services/appearance_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    await SharedPreferences.getInstance();
  });

  test('defaults to volt accent, 16 radius and animations enabled', () async {
    await AppearanceSettingsService.init();
    final settings = AppearanceSettingsService.current;
    expect(settings.accent, AccentColor.volt);
    expect(settings.cornerRadius, 16.0);
    expect(settings.reduceMotion, isFalse);
  });

  test('set persists every field and updates the notifier', () async {
    await AppearanceSettingsService.init();
    final next = const AppearanceSettings(
      accent: AccentColor.violet,
      cornerRadius: 24.0,
      reduceMotion: true,
    );
    await AppearanceSettingsService.set(next);

    expect(AppearanceSettingsService.current, next);
    expect(AppearanceSettingsService.settings.value, next);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('appearance_accent'), 'violet');
    expect(prefs.getDouble('appearance_corner_radius'), 24.0);
    expect(prefs.getBool('appearance_reduce_motion'), isTrue);
  });

  test('init restores persisted values', () async {
    SharedPreferences.setMockInitialValues({
      'appearance_accent': 'pink',
      'appearance_corner_radius': 20.0,
      'appearance_reduce_motion': true,
    });
    await AppearanceSettingsService.init();
    final settings = AppearanceSettingsService.current;
    expect(settings.accent, AccentColor.pink);
    expect(settings.cornerRadius, 20.0);
    expect(settings.reduceMotion, isTrue);
  });

  test('copyWith changes only the supplied fields', () {
    const base = AppearanceSettings();
    final next = base.copyWith(accent: AccentColor.green);
    expect(next.accent, AccentColor.green);
    expect(next.cornerRadius, base.cornerRadius);
    expect(next.reduceMotion, base.reduceMotion);
  });

  test('applyAppearanceTheme swaps the accent, radius and FAB colors', () {
    const settings = AppearanceSettings(
      accent: AccentColor.pink,
      cornerRadius: 24.0,
    );
    final base = ThemeData.light(useMaterial3: true);
    final theme = applyAppearanceTheme(base, settings);

    expect(theme.colorScheme.primary, const Color(0xFFFF5CA8));
    expect(theme.cardTheme.shape, isA<RoundedRectangleBorder>());
    final shape = theme.cardTheme.shape as RoundedRectangleBorder;
    expect(shape.borderRadius, const BorderRadius.all(Radius.circular(24)));

    expect(
      theme.floatingActionButtonTheme.backgroundColor,
      const Color(0xFFFF5CA8),
    );
  });

  testWidgets('appearance screen shows the current accent and radius',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'appearance_accent': 'cyan',
      'appearance_corner_radius': 28.0,
      'appearance_reduce_motion': true,
    });
    await AppearanceSettingsService.init();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => const _AppearanceHarness(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cyan'), findsOneWidget);
    expect(find.text('28'), findsOneWidget);
    expect(find.text('Reduce motion on'), findsOneWidget);
  });
}

// Minimal harness that mirrors the appearance screen state wiring without
// pulling in the router/shell dependencies.
class _AppearanceHarness extends StatefulWidget {
  const _AppearanceHarness();

  @override
  State<_AppearanceHarness> createState() => _AppearanceHarnessState();
}

class _AppearanceHarnessState extends State<_AppearanceHarness> {
  @override
  void initState() {
    super.initState();
    AppearanceSettingsService.settings.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppearanceSettingsService.current;
    return Column(
      children: [
        ListTile(
          title: Text(settings.accent.label),
          subtitle: Text('${settings.cornerRadius.round()}'),
        ),
        Text(settings.reduceMotion ? 'Reduce motion on' : 'Reduce motion off'),
      ],
    );
  }
}
