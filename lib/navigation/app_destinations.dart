/// Single source of truth for the authenticated shell's primary destinations.
///
/// Screens pass [AppNav] values to `ResponsiveAppShell.navIndex`; `HomeNavBar`
/// and `NavSidebar` use the same indices so order changes stay consistent.
abstract final class AppNav {
  static const int chats = 0;
  static const int bestie = 1;
  static const int circles = 2;
  static const int calls = 3;
  static const int status = 4;
  static const int music = 5;
  static const int explore = 6;

  static const int count = 7;

  static const String chatsRoute = '/conversations';
  static const String bestieRoute = '/bestie';
  static const String circlesRoute = '/circles';
  static const String callsRoute = '/recent-calls';
  static const String statusRoute = '/status';
  static const String musicRoute = '/music';
  static const String exploreRoute = '/explore';

  static String routeFor(int index) => switch (index) {
    chats => chatsRoute,
    bestie => bestieRoute,
    circles => circlesRoute,
    calls => callsRoute,
    status => statusRoute,
    music => musicRoute,
    explore => exploreRoute,
    _ => chatsRoute,
  };
}
