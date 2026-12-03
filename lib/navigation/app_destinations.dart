/// Single source of truth for the authenticated shell's primary destinations.
///
/// Screens pass [AppNav] values to `ResponsiveAppShell.navIndex`; `HomeNavBar`
/// and `NavSidebar` use the same indices so order changes stay consistent.
abstract final class AppNav {
  static const int chats = 0;
  static const int circles = 1;
  static const int status = 2;
  static const int calls = 3;
  static const int settings = 4;

  static const int count = 5;

  static const String chatsRoute = '/conversations';
  static const String circlesRoute = '/circles';
  static const String statusRoute = '/status';
  static const String callsRoute = '/recent-calls';
  static const String settingsRoute = '/settings';

  static String routeFor(int index) => switch (index) {
    chats => chatsRoute,
    circles => circlesRoute,
    status => statusRoute,
    calls => callsRoute,
    settings => settingsRoute,
    _ => chatsRoute,
  };
}
