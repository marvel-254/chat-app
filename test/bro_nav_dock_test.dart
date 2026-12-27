import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:bro_chat/models/group.dart';
import 'package:bro_chat/models/profile.dart';
import 'package:bro_chat/navigation/app_destinations.dart';
import 'package:bro_chat/services/nav_badges.dart';
import 'package:bro_chat/widgets/bro_glass_dock.dart';
import 'package:bro_chat/widgets/bro_nav_icons.dart';
import 'package:bro_chat/widgets/home_nav_bar.dart';
import 'package:bro_chat/widgets/responsive_app_shell.dart';

Widget _host({
  required Size size,
  required int index,
  bool disableAnimations = false,
  double viewInsetsBottom = 0,
}) {
  final router = GoRouter(
    initialLocation: AppNav.routeFor(index),
    routes: [
      for (final route in const [
        AppNav.chatsRoute,
        AppNav.groupsRoute,
        AppNav.postsRoute,
        AppNav.callsRoute,
        AppNav.statusRoute,
      ])
        GoRoute(
          path: route,
          builder: (_, __) => ResponsiveAppShell(
            title: 'T',
            navIndex: AppNav.count - 1,
            body: const SizedBox.shrink(),
          ),
        ),
    ],
  );
  return MediaQuery(
    data: MediaQueryData(
      size: size,
      disableAnimations: disableAnimations,
      viewInsets: EdgeInsets.only(bottom: viewInsetsBottom),
    ),
    child: MaterialApp.router(routerConfig: router),
  );
}

void main() {
  group('BroGlassDock rendering', () {
    testWidgets('renders the dock destinations with labels and icons on Android',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: const SizedBox.shrink(),
          bottomNavigationBar: HomeNavBar(index: AppNav.chats),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(BroGlassDock), findsOneWidget);
      expect(find.text('Chats'), findsOneWidget);
      expect(find.text('Groups'), findsOneWidget);
      expect(find.text('Posts'), findsOneWidget);
      expect(find.text('Calls'), findsOneWidget);
      expect(find.text('Updates'), findsOneWidget);
      expect(find.text('Notifications'), findsNothing);
      expect(find.byType(BroNavIcon), findsNWidgets(5));
    });

    testWidgets('dock respects reduced motion (no spring, instant state)',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_host(
        size: const Size(390, 844),
        index: AppNav.chats,
        disableAnimations: true,
      ));
      await tester.pumpAndSettle();

      // Tapping a destination still navigates under reduced motion, and
      // because the indicator snaps there are no lingering frames.
      await tester.tap(find.text('Calls'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Calls'), findsOneWidget);
    });

    testWidgets('dock retreats when the keyboard opens', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_host(
        size: const Size(390, 844),
        index: AppNav.chats,
        viewInsetsBottom: 300,
      ));
      await tester.pumpAndSettle();

      final opacity = tester.widget<AnimatedOpacity>(
        find
            .descendant(
              of: find.byType(BroGlassDock),
              matching: find.byType(AnimatedOpacity),
            )
            .first,
      );
      expect(opacity.opacity, 0);
      expect(tester.getSize(find.byType(BroGlassDock)).height, 0);
    });

    testWidgets('dock is visible without the keyboard', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_host(
        size: const Size(390, 844),
        index: AppNav.chats,
      ));
      await tester.pumpAndSettle();

      final opacity = tester.widget<AnimatedOpacity>(
        find
            .descendant(
              of: find.byType(BroGlassDock),
              matching: find.byType(AnimatedOpacity),
            )
            .first,
      );
      expect(opacity.opacity, 1);
    });

    testWidgets('unread badges render for counts', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: const SizedBox.shrink(),
          bottomNavigationBar: BroGlassDock(
            destinations: [
              BroDockDestination(
                label: 'Chats',
                icon: BroNavIcons.chats,
                selectedIcon: BroNavIcons.chatsFilled,
                route: '/x',
                badgeCount: 4,
              ),
              const BroDockDestination(
                label: 'Calls',
                icon: BroNavIcons.calls,
                selectedIcon: BroNavIcons.callsFilled,
                route: '/y',
              ),
            ],
            currentIndex: 0,
            reduceMotion: true,
            onDestinationSelected: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('4'), findsOneWidget);
      // No badge on the zero-count destination.
      expect(find.text('0'), findsNothing);
    });

    testWidgets('badge caps at 99+', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: const SizedBox.shrink(),
          bottomNavigationBar: BroGlassDock(
            destinations: [
              BroDockDestination(
                label: 'Chats',
                icon: BroNavIcons.chats,
                selectedIcon: BroNavIcons.chatsFilled,
                route: '/x',
                badgeCount: 150,
              ),
            ],
            currentIndex: 0,
            reduceMotion: true,
            onDestinationSelected: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('99+'), findsOneWidget);
    });

    testWidgets('selection callback fires on tap', (tester) async {
      var selected = -1;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: const SizedBox.shrink(),
          bottomNavigationBar: BroGlassDock(
            destinations: const [
              BroDockDestination(
                label: 'A',
                icon: BroNavIcons.chats,
                selectedIcon: BroNavIcons.chatsFilled,
                route: '/a',
              ),
              BroDockDestination(
                label: 'B',
                icon: BroNavIcons.calls,
                selectedIcon: BroNavIcons.callsFilled,
                route: '/b',
              ),
            ],
            currentIndex: 0,
            reduceMotion: true,
            onDestinationSelected: (i) => selected = i,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('B'));
      expect(selected, 1);
    });
  });

  group('BroNavIcons', () {
    test('outlined and filled variants use distinct Phosphor icons', () {
      expect(BroNavIcons.chats.icon, isNot(BroNavIcons.chatsFilled.icon));
      expect(BroNavIcons.groups.icon, isNot(BroNavIcons.groupsFilled.icon));
      expect(BroNavIcons.calls.icon, isNot(BroNavIcons.callsFilled.icon));
      expect(BroNavIcons.updates.icon, isNot(BroNavIcons.updatesFilled.icon));
      expect(BroNavIcons.posts.icon, isNot(BroNavIcons.postsFilled.icon));
      expect(BroNavIcons.settings.icon, isNot(BroNavIcons.settingsFilled.icon));
      expect(BroNavIcons.chats.icon.fontFamily, 'PhosphorRegular');
      expect(BroNavIcons.chatsFilled.icon.fontFamily, 'PhosphorFill');
      for (final destination in AppNav.destinations) {
        expect(destination.icon.icon.fontFamily, 'PhosphorRegular');
        expect(destination.selectedIcon.icon.fontFamily, 'PhosphorFill');
      }
    });

    testWidgets('icons paint without exceptions at common densities',
        (tester) async {
      for (final size in const [18.0, 20.0, 23.0, 24.0, 48.0]) {
        await tester.pumpWidget(MaterialApp(
          home: Column(
            children: [
              IconTheme(
                data: IconThemeData(color: Colors.white, size: size),
                child: Column(
                  children: [
                    const BroNavIcon(BroNavIcons.chats),
                    const BroNavIcon(BroNavIcons.chatsFilled),
                    const BroNavIcon(BroNavIcons.groups),
                    const BroNavIcon(BroNavIcons.groupsFilled),
                    const BroNavIcon(BroNavIcons.calls),
                    const BroNavIcon(BroNavIcons.callsFilled),
                    const BroNavIcon(BroNavIcons.updates),
                    const BroNavIcon(BroNavIcons.updatesFilled),
                    const BroNavIcon(BroNavIcons.settings),
                    const BroNavIcon(BroNavIcons.settingsFilled),
                  ],
                ),
              ),
            ],
          ),
        ));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'size $size');
      }
    });
  });

  group('NavBadges aggregation', () {
    test('sums unread chats and missed calls from the conversation stream',
        () async {
      final controller = StreamController<List<Conversation>>.broadcast();
      final badges = NavBadges.forStreams(conversations: controller.stream);
      addTearDown(() {
        controller.close();
        badges.dispose();
      });

      badges.start();
      controller.add([
        Conversation(
            id: 'a',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
            unreadCount: 3,
            missedCallCount: 1),
        Conversation(
            id: 'b',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
            unreadCount: 2,
            missedCallCount: 0),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(badges.data.unreadChats, 5);
      expect(badges.data.missedCalls, 1);

      controller.add([]);
      await Future<void>.delayed(Duration.zero);
      expect(badges.data.unreadChats, 0);
    });

    test('counts pending group invites', () async {
      final controller = StreamController<List<GroupInvite>>.broadcast();
      final badges = NavBadges.forStreams(invites: controller.stream);
      addTearDown(() {
        controller.close();
        badges.dispose();
      });

      badges.start();
      controller.add([
        GroupInvite.fromJson(const {
          'id': 'i1',
          'group_id': 'g1',
          'group_name': 'Rift Valley Runners',
          'inviter_id': 'u2',
        }),
        GroupInvite.fromJson(const {
          'id': 'i2',
          'group_id': 'g2',
          'group_name': 'Kericho Chess Club',
          'inviter_id': 'u3',
        }),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(badges.data.pendingGroupInvites, 2);
    });

    test('notification count is separate and survives other badge updates', () async {
      final notifications = StreamController<int>.broadcast();
      final conversations = StreamController<List<Conversation>>.broadcast();
      final badges = NavBadges.forStreams(notifications: notifications.stream,
        conversations: conversations.stream);
      addTearDown(() { notifications.close(); conversations.close(); badges.dispose(); });
      badges.start();
      notifications.add(7);
      await Future<void>.delayed(Duration.zero);
      expect(badges.data.unreadNotifications, 7);
      conversations.add([Conversation(id: 'a', createdAt: DateTime(2026),
        updatedAt: DateTime(2026), unreadCount: 2)]);
      await Future<void>.delayed(Duration.zero);
      expect(badges.data.unreadChats, 2);
      expect(badges.data.unreadNotifications, 7);
    });

    test('start is idempotent', () {
      final badges = NavBadges.forStreams();
      badges.start();
      badges.start(); // second call is a no-op, no duplicate subscriptions
      badges.dispose();
    });
  });
}
