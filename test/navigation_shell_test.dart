import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:bro_chat/navigation/app_destinations.dart';
import 'package:bro_chat/navigation/app_navigation_shell.dart';
import 'package:bro_chat/navigation/dock_visibility_controller.dart';
import 'package:bro_chat/navigation/navigation_controller.dart';
import 'package:bro_chat/navigation/swipe_navigation_coordinator.dart';
import 'package:bro_chat/widgets/bro_ambient_background.dart';
import 'package:bro_chat/widgets/bro_glass_dock.dart';
import 'package:bro_chat/widgets/bro_glass_surface.dart';
import 'package:bro_chat/widgets/home_nav_bar.dart';
import 'package:bro_chat/widgets/notification_action.dart';
import 'package:bro_chat/widgets/responsive_app_shell.dart';

class _CounterPage extends StatefulWidget {
  const _CounterPage(this.label);
  final String label;

  @override
  State<_CounterPage> createState() => _CounterPageState();
}

class _CounterPageState extends State<_CounterPage> {
  int _count = 0;

  @override
  Widget build(BuildContext context) => ResponsiveAppShell(
        title: widget.label,
        navIndex: switch (widget.label) { 'Groups' => AppNav.groups, 'Posts' => AppNav.posts,
          'Calls' => AppNav.calls, 'Updates' => AppNav.status, _ => AppNav.chats },
        body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${widget.label} count: $_count'),
          TextButton(onPressed: () => setState(() => _count++), child: const Text('Increment')),
          if (widget.label == 'Chats')
            TextButton(onPressed: () => NavigationController.openChat(context, 'demo'), child: const Text('Open chat')),
          if (widget.label == 'Groups')
            TextButton(onPressed: () => context.push('/groups/detail'), child: const Text('Open detail')),
        ])),
      );
}

GoRouter _router() => GoRouter(
      initialLocation: '/conversations',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (_, __, shell) => AppNavigationShell(navigationShell: shell),
          branches: [
            StatefulShellBranch(routes: [
              GoRoute(path: '/conversations', builder: (_, __) => const _CounterPage('Chats')),
              GoRoute(path: '/chat/:conversationId', builder: (context, state) => Scaffold(
                appBar: AppBar(leading: BackButton(onPressed: () => NavigationController.backTo(context, '/conversations'))),
                body: Text('Chat ${state.pathParameters['conversationId']}'))),
            ]),
            StatefulShellBranch(routes: [GoRoute(path: '/groups', builder: (_, __) => const _CounterPage('Groups'), routes: [
              GoRoute(path: 'detail', builder: (_, __) => const Scaffold(body: Text('Group detail'))),
            ])]),
            StatefulShellBranch(routes: [GoRoute(path: '/posts', builder: (_, __) => const _CounterPage('Posts'))]),
            StatefulShellBranch(routes: [GoRoute(path: '/recent-calls', builder: (_, __) => const _CounterPage('Calls'))]),
            StatefulShellBranch(routes: [GoRoute(path: '/status', builder: (_, __) => const _CounterPage('Updates'))]),
          ],
        ),
        GoRoute(path: '/notifications', builder: (_, __) => const Scaffold(body: Text('Notification center'))),
      ],
    );

ScrollUpdateNotification _scroll(BuildContext context, double delta, {Axis axis = Axis.vertical, int depth = 0}) =>
    ScrollUpdateNotification(
      metrics: FixedScrollMetrics(minScrollExtent: 0, maxScrollExtent: 1000,
        pixels: 100, viewportDimension: 400, axisDirection: axis == Axis.vertical
            ? AxisDirection.down : AxisDirection.right, devicePixelRatio: 1),
      context: context,
      scrollDelta: delta,
      depth: depth,
    );

void main() {
  test('primary order, routes and aliases have one source of truth', () {
    expect(AppNav.destinations.map((d) => d.label), ['Chats', 'Groups', 'Posts', 'Calls', 'Updates']);
    expect(AppNav.destinations.map((d) => d.route), ['/conversations', '/groups', '/posts', '/recent-calls', '/status']);
    expect(AppNav.indexForLocation('/chat/abc'), AppNav.chats);
    expect(AppNav.indexForLocation('/circles'), AppNav.groups);
    expect(AppNav.indexForLocation('/post/abc'), AppNav.posts);
    expect(AppNav.indexForLocation('/app/posts/abc'), AppNav.posts);
    expect(AppNav.indexForLocation('/notifications'), isNull);
    expect(AppNav.isPrimaryRoot('/posts'), isTrue);
    expect(AppNav.isPrimaryRoot('/posts/abc'), isFalse);
  });

  testWidgets('dock scroll uses thresholds and ignores nested and horizontal scroll', (tester) async {
    final controller = DockVisibilityController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('scroll context'))));
    final context = tester.element(find.text('scroll context'));
    controller.handleScroll(_scroll(context, 10));
    expect(controller.value, DockVisibility.expanded);
    controller.handleScroll(_scroll(context, 15));
    expect(controller.value, DockVisibility.collapsed);
    controller.handleScroll(_scroll(context, -8));
    expect(controller.value, DockVisibility.collapsed);
    controller.handleScroll(_scroll(context, -8));
    expect(controller.value, DockVisibility.expanded);
    controller.handleScroll(_scroll(context, 40, depth: 1));
    controller.handleScroll(_scroll(context, 40, axis: Axis.horizontal));
    expect(controller.value, DockVisibility.expanded);
  });

  testWidgets('glass fallback omits blur and ambient texture', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: BroGlassSurface(
      performanceMode: true, child: Text('glass')))));
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('glass'), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: BroGlassSurface(child: Text('glass')))));
    expect(find.byType(BackdropFilter), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: BroAmbientBackground(
      screenType: BroAmbientScreenType.chats, performanceMode: true, child: Text('ambient')))));
    expect(find.byType(Image), findsNothing);
    expect(find.text('ambient'), findsOneWidget);
  });

  testWidgets('swipe reserves Android back edge and accepts the right edge', (tester) async {
    final selections = <int>[];
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SwipeNavigationCoordinator(
      currentIndex: 1, count: 5, onDestinationSelected: selections.add,
      child: const SizedBox.expand(child: ColoredBox(color: Colors.black)),
    ))));
    expect(tester.getSize(find.byType(SwipeNavigationCoordinator)), const Size(390, 844));
    await tester.dragFrom(const Offset(5, 400), const Offset(100, 0));
    await tester.dragFrom(const Offset(5, 810), const Offset(100, 0));
    expect(selections, isEmpty);
    await tester.dragFrom(const Offset(380, 400), const Offset(-100, 0));
    expect(selections, [2]);
  });

  testWidgets('swipe exclusion protects nested horizontal content', (tester) async {
    final selections = <int>[];
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SwipeNavigationCoordinator(
      currentIndex: 1, count: 5, onDestinationSelected: selections.add,
      child: const SwipeNavigationExclusion(child: SizedBox.expand(child: ColoredBox(color: Colors.black))),
    ))));
    expect(tester.getSize(find.byType(SwipeNavigationCoordinator)), const Size(390, 844));
    await tester.dragFrom(const Offset(380, 400), const Offset(-100, 0));
    expect(selections, isEmpty);
  });

  testWidgets('five branches retain state and notifications are a top-bar action', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final router = _router();
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.byType(HomeNavBar), findsOneWidget);
    expect(find.byType(NotificationAction), findsOneWidget);
    expect(tester.widget<BroGlassDock>(find.byType(BroGlassDock)).destinations.length, 5);
    expect(find.text('Notifications'), findsNothing);
    await tester.tap(find.text('Increment'));
    await tester.pump();
    expect(find.text('Chats count: 1'), findsOneWidget);
    await tester.tap(find.text('Groups'));
    await tester.pumpAndSettle();
    expect(find.text('Groups count: 0'), findsOneWidget);
    await tester.tap(find.text('Increment'));
    await tester.pump();
    await tester.tap(find.text('Chats'));
    await tester.pumpAndSettle();
    expect(find.text('Chats count: 1'), findsOneWidget);
    await tester.tap(find.text('Groups'));
    await tester.pumpAndSettle();
    expect(find.text('Groups count: 1'), findsOneWidget);
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('Notification center'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Groups count: 1'), findsOneWidget);
  });

  testWidgets('pushed chat keeps list state and direct chat has a safe fallback', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final router = _router();
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Increment'));
    await tester.pump();
    await tester.tap(find.text('Open chat'));
    await tester.pumpAndSettle();
    expect(find.text('Chat demo'), findsOneWidget);
    expect(find.byType(HomeNavBar), findsNothing);
    expect(NavigationController.locationOf(router), '/chat/demo');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Chats count: 1'), findsOneWidget);
    expect(find.byType(HomeNavBar), findsOneWidget);
    router.go('/chat/direct');
    await tester.pumpAndSettle();
    expect(find.text('Chat direct'), findsOneWidget);
    expect(find.byType(HomeNavBar), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Chats count: 0'), findsOneWidget);
  });

  testWidgets('nested group route hides dock and Android back restores root', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final router = _router();
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Groups'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open detail'));
    await tester.pumpAndSettle();
    expect(find.text('Group detail'), findsOneWidget);
    expect(find.byType(HomeNavBar), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Groups count: 0'), findsOneWidget);
    expect(find.byType(HomeNavBar), findsOneWidget);
  });
}
