import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'app_destinations.dart';
import 'dock_visibility_controller.dart';

/// Presentation scope provided by the persistent GoRouter shell. It never
/// duplicates destination/route state; GoRouter remains the sole source.
class AppNavigationScope extends InheritedWidget {
  const AppNavigationScope({super.key, required super.child,
    required this.shell, required this.location, required this.visibility,
    required this.viewportWidth});

  final StatefulNavigationShell shell;
  final String location;
  final DockVisibilityController visibility;
  final double viewportWidth;

  int get index => shell.currentIndex;
  bool get primaryRoot => AppNav.isPrimaryRoot(location);

  static AppNavigationScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppNavigationScope>();

  @override
  bool updateShouldNotify(AppNavigationScope oldWidget) =>
      shell != oldWidget.shell || index != oldWidget.index ||
      location != oldWidget.location || visibility != oldWidget.visibility ||
      viewportWidth != oldWidget.viewportWidth;
}

abstract final class NavigationController {
  /// GoRouter 14's configuration URI ignores imperative pushes by default;
  /// the leaf match is the actual visible route and also handles shell branches.
  static String locationOf(GoRouter? router) => router == null ? '' :
      router.routerDelegate.currentConfiguration.lastOrNull?.matchedLocation ??
      router.routerDelegate.currentConfiguration.uri.path;

  static void select(BuildContext context, int index) {
    final scope = AppNavigationScope.maybeOf(context);
    final router = GoRouter.maybeOf(context);
    final current = scope?.index ?? AppNav.indexForLocation(locationOf(router));
    final path = scope?.location ?? locationOf(router);
    if (current == index && (path.isEmpty || AppNav.isPrimaryRoot(path))) return;
    scope?.visibility.reset();
    if (scope != null) {
      scope.shell.goBranch(index, initialLocation: current == index);
    } else {
      router?.go(AppNav.routeFor(index));
    }
  }

  static void openNotifications(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    if (AppNav.normalize(locationOf(router)) == AppNav.notificationsRoute) return;
    router.push(AppNav.notificationsRoute);
  }

  static void openSettings(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    if (AppNav.normalize(locationOf(router)) == AppNav.settingsRoute) return;
    router.push(AppNav.settingsRoute);
  }

  static void openChat(BuildContext context, String conversationId, {Object? extra, bool replace = false}) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    final route = '/chat/$conversationId';
    if (AppNav.normalize(locationOf(router)) == route) return;
    if (replace && AppNav.normalize(locationOf(router)).startsWith('/chat/')) {
      if (router.canPop()) {
        router.pushReplacement(route, extra: extra);
      } else {
        router.go(route, extra: extra);
      }
    } else {
      router.push(route, extra: extra);
    }
  }

  static void backTo(BuildContext context, String fallback,
      {Object? result}) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    if (router.canPop()) {
      router.pop(result);
    } else {
      router.go(fallback);
    }
  }
}
