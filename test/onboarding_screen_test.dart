import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'package:bro_chat/screens/auth/onboarding_screen.dart';

void _dumpCaughtException(WidgetTester tester) {
  final error = tester.takeException();
  if (error != null) {
    debugPrint('BRO OVERFLOW RENDER TREE');
    debugDumpRenderTree();
  }
  expect(error, isNull);
}


Widget _buildApp({
  bool disableAnimations = true,
  ThemeData? theme,
}) {
  final router = GoRouter(
    initialLocation: '/onboarding',
    routes: [
      GoRoute(
        path: '/onboarding',
        builder: (_, __) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (_, __) => const Scaffold(
          body: Center(child: Text('login-destination')),
        ),
      ),
    ],
  );
  return MaterialApp.router(
    theme: theme,
    routerConfig: router,
    builder: (context, child) {
      return MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(disableAnimations: disableAnimations),
        child: child!,
      );
    },
  );
}

class _ThrowingSharedPreferencesStore extends InMemorySharedPreferencesStore {
  _ThrowingSharedPreferencesStore({Map<String, Object>? initialData})
      : super.withData(initialData ?? {});

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == 'flutter.bro_onboarding_seen') {
      throw Exception('Simulated SharedPreferences write failure');
    }
    return super.setValue(valueType, key, value);
  }
}

Future<void> _walkThroughPages(WidgetTester tester) async {
  await tester.tap(find.text('Next'));
  await tester.pumpAndSettle(const Duration(seconds: 1));
  _dumpCaughtException(tester);
  await tester.tap(find.text('Next'));
  await tester.pumpAndSettle(const Duration(seconds: 1));
  _dumpCaughtException(tester);
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle(const Duration(seconds: 1));
  _dumpCaughtException(tester);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    onboardingCompleted = false;
  });

  testWidgets('walks through all four pages to get started', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(_buildApp(disableAnimations: true));
    await tester.pumpAndSettle();

    // Step 0.
    expect(find.text('YOUR PEOPLE, CLOSER'), findsOneWidget);
    expect(find.text('For the people who feel like home.'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    // Step 1.
    expect(find.text('Your circle. Your rules.'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    // Step 2.
    expect(find.text('Fast. Personal. Yours.'), findsOneWidget);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    // Survey.
    expect(find.text('Start with your people.'), findsOneWidget);

    // Finish on the survey -> auth prompt, then sign in.
    await tester.tap(find.text('Finish setup'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(find.text('Ready when you are.'), findsOneWidget);
    expect(find.text('Create account'), findsOneWidget);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(find.text('login-destination'), findsOneWidget);
    expect(onboardingCompleted, isTrue);
  });

  testWidgets('skip marks onboarding complete and jumps to the login route',
      (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(_buildApp(disableAnimations: true));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    expect(find.text('login-destination'), findsOneWidget);
    expect(onboardingCompleted, isTrue);
  });

  testWidgets('page segments expose labeled, tappable semantics',
      (tester) async {
    await tester.pumpWidget(_buildApp(disableAnimations: true));
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Go to page 1 of 4'), findsOneWidget);
    expect(find.bySemanticsLabel('Go to page 2 of 4'), findsOneWidget);
    expect(find.bySemanticsLabel('Go to page 3 of 4'), findsOneWidget);
    expect(find.bySemanticsLabel('Go to page 4 of 4'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Go to page 4 of 4'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(find.text('Start with your people.'), findsOneWidget);
  });

  testWidgets('back button returns to the previous page', (tester) async {
    await tester.pumpWidget(_buildApp(disableAnimations: true));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Back'), findsNothing);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('Your circle. Your rules.'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('For the people who feel like home.'), findsOneWidget);
  });

  testWidgets('first-run route renders before animation completes',
      (tester) async {
    await tester.pumpWidget(_buildApp(disableAnimations: true));
    await tester.pumpAndSettle();

    expect(find.text('For the people who feel like home.'), findsOneWidget);
  });

  testWidgets('renders all pages without overflow on a compact Android viewport',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());
    addTearDown(() => tester.view.resetDevicePixelRatio());

    await tester.pumpWidget(_buildApp(disableAnimations: true));
    await tester.pumpAndSettle();
    _dumpCaughtException(tester);

    await _walkThroughPages(tester);
    expect(find.text('Start with your people.'), findsOneWidget);
    _dumpCaughtException(tester);
  });

  testWidgets('renders all pages without overflow on a wide web viewport',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(_buildApp(disableAnimations: true));
    await tester.pumpAndSettle();
    _dumpCaughtException(tester);

    await _walkThroughPages(tester);
    expect(find.text('Start with your people.'), findsOneWidget);
    _dumpCaughtException(tester);
  });

  testWidgets('renders the flow in the dark theme', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      _buildApp(
        disableAnimations: true,
        theme: ThemeData.dark(useMaterial3: true),
      ),
    );
    await tester.pumpAndSettle();
    _dumpCaughtException(tester);

    expect(find.text('For the people who feel like home.'), findsOneWidget);
    await _walkThroughPages(tester);
    expect(find.text('Start with your people.'), findsOneWidget);
    _dumpCaughtException(tester);
  });

  group('onboarding persistence failure', () {
    testWidgets(
        'shows error and stays on onboarding when write fails (no redirect loop)',
        (tester) async {
      SharedPreferencesStorePlatform.instance = _ThrowingSharedPreferencesStore();

      await tester.pumpWidget(_buildApp(disableAnimations: true));
      await tester.pumpAndSettle();

      await _walkThroughPages(tester);

      await tester.tap(find.text('Finish setup'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not save onboarding status'),
          findsOneWidget);
      expect(find.text('Start with your people.'), findsOneWidget);
      expect(find.text('login-destination'), findsNothing);
    });

    testWidgets('retry succeeds after write failure and navigates to login',
        (tester) async {
      SharedPreferencesStorePlatform.instance = _ThrowingSharedPreferencesStore();

      await tester.pumpWidget(_buildApp(disableAnimations: true));
      await tester.pumpAndSettle();

      await _walkThroughPages(tester);

      await tester.tap(find.text('Finish setup'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not save onboarding status'),
          findsOneWidget);

      SharedPreferences.setMockInitialValues({});
      await tester.tap(find.text('Finish setup'));
      await tester.pumpAndSettle(const Duration(seconds: 1));

      expect(find.text('Ready when you are.'), findsOneWidget);
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle(const Duration(seconds: 1));

      expect(find.text('login-destination'), findsOneWidget);
    });
  });
}
