import 'package:go_router/go_router.dart';

import '../screens/notifications/notification_center_screen.dart';

/// Route seam for the notification center (Layer 3). Keeps the route table in
/// main.dart minimal — new notification destinations register here.
abstract final class NotificationRoutePaths {
  static const center = '/notifications';
}

List<RouteBase> buildNotificationRoutes() => [
      GoRoute(
        path: NotificationRoutePaths.center,
        builder: (_, __) => const NotificationCenterScreen(),
      ),
    ];
