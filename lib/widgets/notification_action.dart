import 'package:flutter/material.dart';

import '../navigation/navigation_controller.dart';
import '../services/nav_badges.dart';
import 'bro_nav_icons.dart';

/// Dedicated top-bar entry point; never a primary destination.
class NotificationAction extends StatefulWidget {
  const NotificationAction({super.key});

  @override
  State<NotificationAction> createState() => _NotificationActionState();
}

class _NotificationActionState extends State<NotificationAction> {
  @override
  void initState() {
    super.initState();
    NavBadges.instance.start();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: NavBadges.instance,
        builder: (context, _) {
          final count = NavBadges.instance.data.unreadNotifications;
          return Semantics(
            button: true,
            enabled: true,
            focusable: true,
            label: count > 0 ? 'Notifications, $count unread' : 'Notifications',
            onTap: () => NavigationController.openNotifications(context),
            child: ExcludeSemantics(child: IconButton(
              tooltip: 'Notifications',
              onPressed: () => NavigationController.openNotifications(context),
              icon: Badge(
                isLabelVisible: count > 0,
                label: Text(count > 99 ? '99+' : '$count'),
                child: const BroNavIcon(BroNavIcons.notifications, size: 23),
              ),
            )),
          );
        },
      );
}
