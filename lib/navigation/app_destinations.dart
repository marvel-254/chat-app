import 'package:flutter/foundation.dart';

import '../widgets/bro_nav_icons.dart';

/// The ordered, single source of truth for BRO's primary destinations.
/// Route aliases are resolved here too; notification and settings routes are
/// deliberately not primary destinations.
@immutable
class AppDestination {
  const AppDestination({
    required this.index,
    required this.label,
    required this.route,
    required this.icon,
    required this.selectedIcon,
    this.matches = const <String>[],
  });

  final int index;
  final String label;
  final String route;
  final BroNavIconData icon;
  final BroNavIconData selectedIcon;
  final List<String> matches;
}

abstract final class AppNav {
  static const chats = 0;
  static const groups = 1;
  static const posts = 2;
  static const calls = 3;
  static const status = 4;
  static const count = 5;

  static const chatsRoute = '/conversations';
  static const groupsRoute = '/groups';
  static const postsRoute = '/posts';
  static const callsRoute = '/recent-calls';
  static const statusRoute = '/status';
  static const notificationsRoute = '/notifications';
  static const settingsRoute = '/settings';

  static const destinations = <AppDestination>[
    AppDestination(
      index: chats,
      label: 'Chats',
      route: chatsRoute,
      icon: BroNavIcons.chats,
      selectedIcon: BroNavIcons.chatsFilled,
      matches: ['/conversations', '/chat', '/suggest-friends', '/bestie', '/explore'],
    ),
    AppDestination(
      index: groups,
      label: 'Groups',
      route: groupsRoute,
      icon: BroNavIcons.groups,
      selectedIcon: BroNavIcons.groupsFilled,
      matches: ['/groups', '/circles'],
    ),
    AppDestination(
      index: posts,
      label: 'Posts',
      route: postsRoute,
      icon: BroNavIcons.posts,
      selectedIcon: BroNavIcons.postsFilled,
      matches: ['/posts', '/post'],
    ),
    AppDestination(
      index: calls,
      label: 'Calls',
      route: callsRoute,
      icon: BroNavIcons.calls,
      selectedIcon: BroNavIcons.callsFilled,
      matches: ['/recent-calls', '/call'],
    ),
    AppDestination(
      index: status,
      label: 'Updates',
      route: statusRoute,
      icon: BroNavIcons.updates,
      selectedIcon: BroNavIcons.updatesFilled,
      matches: ['/status'],
    ),
  ];

  static AppDestination destination(int index) =>
      destinations[index.clamp(0, count - 1).toInt()];

  static String routeFor(int index) => index >= 0 && index < count
      ? destinations[index].route
      : chatsRoute;

  static String normalize(String location) {
    var path = Uri.tryParse(location)?.path ?? location;
    if (path == '/app' || path.startsWith('/app/')) {
      final stripped = path.substring(4);
      path = stripped.isEmpty ? '/' : stripped;
    }
    if (path.length > 1 && path.endsWith('/')) path = path.substring(0, path.length - 1);
    return path;
  }

  static bool _matches(String path, String route) =>
      path == route || path.startsWith('$route/');

  /// Returns null for utility screens, authentication and unknown routes.
  static int? indexForLocation(String location) {
    final path = normalize(location);
    for (final destination in destinations) {
      if (destination.matches.any((route) => _matches(path, route))) {
        return destination.index;
      }
    }
    return null;
  }

  /// The dock is shown on the five root screens, not over nested/fullscreen UI.
  static bool isPrimaryRoot(String location) {
    final path = normalize(location);
    return destinations.any((destination) => destination.route == path);
  }
}
