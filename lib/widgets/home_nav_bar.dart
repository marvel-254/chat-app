import 'package:flutter/material.dart';

import '../navigation/app_destinations.dart';
import '../navigation/dock_visibility_controller.dart';
import '../navigation/navigation_controller.dart';
import '../services/nav_badges.dart';
import '../theme/app_colors.dart' as app_colors;
import '../ui/motion.dart';
import 'bro_glass_dock.dart';

/// Compact navigation host. Destination definitions and routing are centralized;
/// only badge and visibility presentation are owned here.
class HomeNavBar extends StatefulWidget {
  const HomeNavBar({super.key, required this.index, this.visibility});

  final int index;
  final DockVisibilityController? visibility;

  @override
  State<HomeNavBar> createState() => _HomeNavBarState();
}

class _HomeNavBarState extends State<HomeNavBar> {
  @override
  void initState() {
    super.initState();
    NavBadges.instance.start();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.visibility ?? AppNavigationScope.maybeOf(context)?.visibility;
    return ListenableBuilder(
      listenable: Listenable.merge([NavBadges.instance, if (controller != null) controller]),
      builder: (context, _) => AnimatedPadding(
        duration: reduceMotionOf(context) ? Duration.zero : const Duration(milliseconds: 180),
        padding: EdgeInsets.fromLTRB(16, 0, 16,
          MediaQuery.viewInsetsOf(context).bottom > 24 || controller?.value == DockVisibility.hidden
            ? 0 : app_colors.BroAmbientTokens.dockMargin),
        child: BroGlassDock(
          destinations: BroGlassDock.destinationsFor(NavBadges.instance.data),
          currentIndex: widget.index.clamp(0, AppNav.count - 1).toInt(),
          reduceMotion: reduceMotionOf(context),
          visibility: controller?.value ?? DockVisibility.expanded,
          onExpand: controller?.expand,
          onDestinationSelected: (index) => NavigationController.select(context, index),
        ),
      ),
    );
  }
}
