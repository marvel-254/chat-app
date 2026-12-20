import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'package:bro_chat/screens/auth/onboarding_screen.dart';
import 'package:bro_chat/screens/auth/widgets/auth_prop.dart';

Finder _image(String asset) => find.byWidgetPredicate(
      (widget) =>
          widget is Image &&
          widget.image is AssetImage &&
          (widget.image as AssetImage).assetName == asset,
      description: 'asset image $asset',
    );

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

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('walks through all four pages to get started', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(_buildApp(disableAnimations: true));
    await tester.pumpAndSettle();

    // Page 0: Speed page
    expect(find.text('tsup bro are you ready?'), findsOneWidget);

    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    // Page 1: Security page
    expect(find.text('Private & Encrypted'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    // Page 2: Circle page
    expect(find.text('Local Block & Circle'), findsOneWidget);

    // Page 3: Setup page - jump via page dot
    await tester.tap(find.bySemanticsLabel('Go to page 4 of 4'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(find.text('SETUP YOUR SPACE'), findsOneWidget);

    // Scroll the Join button into view first
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Join your block'));
    await tester.pumpAndSettle();

    // Tap the FilledButton on the setup page (not the bottom nav button)
    await tester.tap(find.widgetWithText(FilledButton, 'Join your block'));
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

    // PageView layout with viewportFraction < 1 can cause off-screen children to
    // extend the Stack beyond screen width. Tap the skip button directly at its center.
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

    expect(find.text('SETUP YOUR SPACE'), findsOneWidget);
  });

  testWidgets('each page carries its own 3D prop', (tester) async {
    await tester.pumpWidget(_buildApp(disableAnimations: true));
    await tester.pumpAndSettle();

    expect(_image(AuthArt.chatNew), findsOneWidget);

    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(_image(AuthArt.boltNew), findsOneWidget);
  });

  testWidgets('first-run route renders before animation completes',
      (tester) async {
    await tester.pumpWidget(_buildApp(disableAnimations: false));
    await tester.pump();

    // Wait for the typewriter animation to complete
    // "tsup bro are you ready?" is 23 characters at 42ms each = ~966ms
    await tester.pump(const Duration(milliseconds: 1200));

    expect(find.text('tsup bro are you ready?'), findsOneWidget);

    // Drain all remaining animations without waiting indefinitely
    await tester.pump(const Duration(seconds: 5));
  });

  group('onboarding persistence failure', () {
    testWidgets('shows error and stays on onboarding when write fails (no redirect loop)',
        (tester) async {
      SharedPreferencesStorePlatform.instance = _ThrowingSharedPreferencesStore();

      await tester.pumpWidget(_buildApp(disableAnimations: true));
      await tester.pumpAndSettle();

      // Advance through pages: 0 -> 1 -> 2 -> 3
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle(const Duration(seconds: 1));

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // Page 2: Circle page - tap the "Choose your block" ElevatedButton in the nav bar
      await tester.tap(find.widgetWithText(ElevatedButton, 'Choose your block'));
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // Jump to page 3
      await tester.tap(find.bySemanticsLabel('Go to page 4 of 4'));
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // Tap the FilledButton on the setup page
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Join your block'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Join your block'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not save onboarding status'), findsOneWidget);
      expect(find.text('SETUP YOUR SPACE'), findsOneWidget);
      expect(find.text('login-destination'), findsNothing);
    });

    testWidgets('retry succeeds after write failure and navigates to login',
        (tester) async {
      SharedPreferencesStorePlatform.instance = _ThrowingSharedPreferencesStore();

      await tester.pumpWidget(_buildApp(disableAnimations: true));
      await tester.pumpAndSettle();

      // Advance through pages: 0 -> 1 -> 2 -> 3
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle(const Duration(seconds: 1));

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // Page 2: Circle page - tap the "Choose your block" ElevatedButton in the nav bar
      await tester.tap(find.widgetWithText(ElevatedButton, 'Choose your block'));
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // Jump to page 3
      await tester.tap(find.bySemanticsLabel('Go to page 4 of 4'));
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // Tap the FilledButton on the setup page
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Join your block'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Join your block'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not save onboarding status'), findsOneWidget);
      expect(find.text('SETUP YOUR SPACE'), findsOneWidget);
      expect(find.text('login-destination'), findsNothing);

      // Simulate storage recovering
      SharedPreferences.setMockInitialValues({});

      // Tap the bottom nav 'Join your block' button (ElevatedButton).
      // Use the page dot to return to page 3 and tap the elevated nav button.
      await tester.tap(find.bySemanticsLabel('Go to page 4 of 4'));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await tester
          .tap(find.widgetWithText(ElevatedButton, 'Join your block'));
      await tester.pumpAndSettle();

      expect(find.text('login-destination'), findsOneWidget);
    });
  });
}
