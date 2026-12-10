import 'package:bro_chat/routes/settings_route_paths.dart';
import 'package:bro_chat/routes/settings_routes.dart';
import 'package:bro_chat/screens/settings/settings_home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  test('settings route seam keeps category and dedicated paths available', () {
    final paths = buildSettingsRoutes()
        .whereType<GoRoute>()
        .map((route) => route.path)
        .toSet();

    expect(
      paths,
      containsAll({
        SettingsRoutePaths.home,
        SettingsRoutePaths.profile,
        SettingsRoutePaths.privacy,
        SettingsRoutePaths.chats,
        SettingsRoutePaths.notifications,
        SettingsRoutePaths.security,
        SettingsRoutePaths.account,
        SettingsRoutePaths.about,
        SettingsRoutePaths.appearance,
        SettingsRoutePaths.closeFriends,
        SettingsRoutePaths.linkedDevices,
        SettingsRoutePaths.digitalAvatar,
      }),
    );
  });

  testWidgets('renders grouped settings categories and existing destinations', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_settingsApp());
    await tester.pump();

    for (final title in [
      'Profile',
      'Digital Avatar',
      'Privacy & Safety',
      'Close Friends',
      'Chats',
      'Notifications',
      'Appearance',
      'Security',
      'Linked Devices',
      'Account',
      'About App',
    ]) {
      expect(find.text(title, skipOffstage: false), findsWidgets);
    }
  });

  testWidgets('opens a settings destination and returns to the hub', (
    tester,
  ) async {
    await tester.pumpWidget(_settingsApp());
    await tester.pump();
    await tester.tap(find.text('Profile'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Profile destination'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(SettingsHomeScreen), findsOneWidget);
  });

  testWidgets('fits compact and wide responsive shells without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_settingsApp());
    await tester.pump();
    expect(find.byType(SettingsHomeScreen), findsOneWidget);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(1280, 900);
    await tester.pump();
    expect(find.byType(SettingsHomeScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Widget _settingsApp() {
  final router = GoRouter(
    initialLocation: SettingsRoutePaths.home,
    routes: [
      GoRoute(
        path: SettingsRoutePaths.home,
        builder: (_, __) => const SettingsHomeScreen(),
      ),
      GoRoute(
        path: SettingsRoutePaths.profile,
        builder: (context, _) => Scaffold(
          appBar: AppBar(
            leading: BackButton(onPressed: () => context.pop()),
            title: const Text('Profile destination'),
          ),
        ),
      ),
      GoRoute(
        path: SettingsRoutePaths.notifications,
        builder: (context, _) => Scaffold(
          appBar: AppBar(
            leading: BackButton(onPressed: () => context.pop()),
            title: const Text('Notifications destination'),
          ),
        ),
      ),
      for (final path in [
        SettingsRoutePaths.privacy,
        SettingsRoutePaths.chats,
        SettingsRoutePaths.security,
        SettingsRoutePaths.account,
        SettingsRoutePaths.about,
        SettingsRoutePaths.appearance,
        SettingsRoutePaths.closeFriends,
        SettingsRoutePaths.linkedDevices,
        SettingsRoutePaths.digitalAvatar,
      ])
        GoRoute(
          path: path,
          builder: (_, __) => Scaffold(body: Text(path)),
        ),
    ],
  );

  return MaterialApp.router(routerConfig: router);
}
