import 'package:flutter/material.dart';

import '../theme/app_colors.dart' as app_colors;
import 'motion.dart';

/// A restrained horizontal fade for page-level navigation.
class BroPageTransitionsBuilder extends PageTransitionsBuilder {
  const BroPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (reduceMotionOf(context) ||
        MediaQuery.sizeOf(context).width >= app_colors.desktopWideBreakpoint) {
      return child;
    }

    final transition = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final position = Tween<Offset>(
      begin: const Offset(0.025, 0),
      end: Offset.zero,
    ).animate(transition);

    return FadeTransition(
      opacity: transition,
      child: SlideTransition(position: position, child: child),
    );
  }
}
