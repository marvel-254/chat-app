/// Single source of truth for the authenticated shell's primary destinations.
///
/// Screens pass [AppNav] values to `ResponsiveAppShell.navIndex`; `HomeNavBar`
/// and `NavSidebar` use the same indices so order changes stay consistent.
abstract final class AppNav {
  static const int chats = 0;
  static const int discover = 1;
  static const int circles = 2;
  static const int status = 3;
  static const int calls = 4;
  static const int settings = 5;

  static const int count = 6;

  static const String chatsRoute = '/conversations';
  static const String discoverRoute = '/discover';
  static const String circlesRoute = '/circles';
  static const String statusRoute = '/status';
  static const String callsRoute = '/recent-calls';
  static const String settingsRoute = '/settings';

  static String routeFor(int index) => switch (index) {
    chats => chatsRoute,
    discover => discoverRoute,
    circles => circlesRoute,
    status => statusRoute,
    calls => callsRoute,
    settings => settingsRoute,
    _ => chatsRoute,
  };
}
