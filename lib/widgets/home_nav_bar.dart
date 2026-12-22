import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../navigation/app_destinations.dart';
import '../services/nav_badges.dart';
import '../ui/motion.dart';
import 'bro_glass_dock.dart';
import 'bro_nav_icons.dart';

/// The compact-width primary navigation bar.
///
/// Hosts the floating BRO glass dock: a translucent, hairline-bordered pill
/// with a spring-loaded active indicator, custom vector icons and live
/// unread badges. The bar keeps its historical widget name and [index]
/// contract so the responsive shell and its tests stay untouched; the
/// visuals live in [BroGlassDock].
class HomeNavBar extends StatefulWidget {
  const HomeNavBar({super.key, required this.index});

  /// Indices come from [AppNav].
  final int index;

  @override
  State<HomeNavBar> createState() => _HomeNavBarState();
}

class _HomeNavBarState extends State<HomeNavBar> {
  @override
  void initState() {
    super.initState();
    // Start the shared badge stream (idempotent); the dock re-renders via
    // the ListenableBuilder below when unread counts change.
    NavBadges.instance.start();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: NavBadges.instance,
      builder: (context, _) {
        final badges = NavBadges.instance.data;
        return Padding(
          // Horizontal + bottom margins float the dock; the dock itself
          // reserves the system nav-bar inset via SafeArea.
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: BroGlassDock(
            destinations: [
              BroDockDestination(
                label: 'Chats',
                icon: BroNavIcons.chats,
                selectedIcon: BroNavIcons.chatsFilled,
                route: AppNav.chatsRoute,
                badgeCount: badges.unreadChats,
              ),
              BroDockDestination(
                label: 'Groups',
                icon: BroNavIcons.groups,
                selectedIcon: BroNavIcons.groupsFilled,
                route: AppNav.groupsRoute,
                badgeCount: badges.pendingGroupInvites,
              ),
              BroDockDestination(
                label: 'Notifications',
                icon: BroNavIcons.notifications,
                selectedIcon: BroNavIcons.notificationsFilled,
                route: AppNav.notificationsRoute,
                badgeCount: badges.unreadNotifications,
              ),
              BroDockDestination(
                label: 'Posts',
                icon: BroNavIcons.posts,
                selectedIcon: BroNavIcons.postsFilled,
                route: AppNav.postsRoute,
                badgeCount: 0,
              ),
              BroDockDestination(
                label: 'Calls',
                icon: BroNavIcons.calls,
                selectedIcon: BroNavIcons.callsFilled,
                route: AppNav.callsRoute,
                badgeCount: badges.missedCalls,
              ),
              BroDockDestination(
                label: 'Updates',
                icon: BroNavIcons.updates,
                selectedIcon: BroNavIcons.updatesFilled,
                route: AppNav.statusRoute,
              ),
            ],
            currentIndex: widget.index.clamp(0, AppNav.count - 1),
            reduceMotion: reduceMotionOf(context),
            onDestinationSelected: (i) =>
                context.go(AppNav.routeFor(i)),
          ),
        );
      },
    );
  }
}