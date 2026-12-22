/// Single source of truth for the authenticated shell's primary destinations.
///
/// Screens pass [AppNav] values to `ResponsiveAppShell.navIndex`; `HomeNavBar`
/// and `NavSidebar` use the same indices so order changes stay consistent.
abstract final class AppNav {
  static const int chats = 0;
  static const int groups = 1;
  static const int posts = 2;
  static const int calls = 3;
  static const int status = 4;
  static const int notifications = 5;

  static const int count = 6;

  static const String chatsRoute = '/conversations';
  static const String groupsRoute = '/groups';
  static const String postsRoute = '/posts';
  static const String callsRoute = '/recent-calls';
  static const String statusRoute = '/status';
  static const String notificationsRoute = '/notifications';

  static String routeFor(int index) => switch (index) {
        chats => chatsRoute,
        groups => groupsRoute,
        posts => postsRoute,
        calls => callsRoute,
        status => statusRoute,
        notifications => notificationsRoute,
        _ => chatsRoute,
      };
}
