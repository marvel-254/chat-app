import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'package:bro_chat/screens/auth/onboarding_screen.dart';

Widget _buildApp({bool disableAnimations = true}) {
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

/// Advances through the four premium pages (0 -> 3) using the CTA labels.
Future<void> _walkThroughPages(WidgetTester tester) async {
  await tester.tap(find.text('Show me groups'));
  await tester.pumpAndSettle(const Duration(seconds: 1));
  await tester.tap(find.text('See features'));
  await tester.pumpAndSettle(const Duration(seconds: 1));
  await tester.tap(find.text('Personalize'));
  await tester.pumpAndSettle(const Duration(seconds: 1));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('walks through all four premium pages to get started',
      (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(_buildApp(disableAnimations: true));
    await tester.pumpAndSettle();

    // Page 0: premium intro
    expect(find.text('YOUR PEOPLE. CLOSER.'), findsOneWidget);

    await tester.tap(find.text('Show me groups'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    // Page 1: conversations demo
    expect(find.text('Real conversations, no algorithms.'), findsOneWidget);

    await tester.tap(find.text('See features'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    // Page 2: features showcase
    expect(find.text("Everything you need, nothing you don't."), findsOneWidget);

    await tester.tap(find.text('Personalize'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    // Page 3: personalization survey
    expect(find.text('Make BRO yours.'), findsOneWidget);

    // Finish on the last page -> auth entrance, then sign in.
    await tester.tap(find.text("Let's go"));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(find.text('Sign In'), findsOneWidget);
    await tester.tap(find.text('Sign In'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(find.text('login-destination'), findsOneWidget);
    expect(onboardingCompleted, isTrue);
  });

  testWidgets('skip jumps straight to the login route', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(_buildApp(disableAnimations: true));
    await tester.pumpAndSettle();

    final skipButton = find.text('Skip to sign in');
    await tester.ensureVisible(skipButton);
    await tester.pumpAndSettle();
    await tester.tap(skipButton);
    await tester.pumpAndSettle();

    expect(find.text('login-destination'), findsOneWidget);
  });

  testWidgets('page dots expose labeled, tappable semantics', (tester) async {
    await tester.pumpWidget(_buildApp(disableAnimations: true));
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Go to page 1 of 4'), findsOneWidget);
    expect(find.bySemanticsLabel('Go to page 2 of 4'), findsOneWidget);
    expect(find.bySemanticsLabel('Go to page 3 of 4'), findsOneWidget);
    expect(find.bySemanticsLabel('Go to page 4 of 4'), findsOneWidget);

    // Tap last page dot
    await tester.tap(find.bySemanticsLabel('Go to page 4 of 4'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(find.text('Make BRO yours.'), findsOneWidget);
  });

  testWidgets('first-run route renders before animation completes',
      (tester) async {
    await tester.pumpWidget(_buildApp(disableAnimations: true));
    await tester.pumpAndSettle();

    // With reduced motion the intro renders its headline immediately.
    expect(find.text('YOUR PEOPLE. CLOSER.'), findsOneWidget);
  });

  group('onboarding persistence failure', () {
    testWidgets('shows error and stays on onboarding when write fails (no redirect loop)',
        (tester) async {
      SharedPreferencesStorePlatform.instance = _ThrowingSharedPreferencesStore();

      await tester.pumpWidget(_buildApp(disableAnimations: true));
      await tester.pumpAndSettle();

      await _walkThroughPages(tester);

      // Tap "Let's go" on the final page -> markOnboardingComplete throws.
      await tester.tap(find.text("Let's go"));
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not save onboarding status'), findsOneWidget);
      expect(find.text('Make BRO yours.'), findsOneWidget);
      expect(find.text('login-destination'), findsNothing);
    });

    testWidgets('retry succeeds after write failure and navigates to login',
        (tester) async {
      SharedPreferencesStorePlatform.instance = _ThrowingSharedPreferencesStore();

      await tester.pumpWidget(_buildApp(disableAnimations: true));
      await tester.pumpAndSettle();

      await _walkThroughPages(tester);

      // First attempt fails.
      await tester.tap(find.text("Let's go"));
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not save onboarding status'), findsOneWidget);

      // Reset the mock store (clears the throwing instance) and retry.
      SharedPreferences.setMockInitialValues({});
      await tester.tap(find.text("Let's go"));
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // Successful save shows the auth entrance, then sign in reaches login.
      expect(find.text('Sign In'), findsOneWidget);
      await tester.tap(find.text('Sign In'));
      await tester.pumpAndSettle(const Duration(seconds: 1));

      expect(find.text('login-destination'), findsOneWidget);
    });
  });
}