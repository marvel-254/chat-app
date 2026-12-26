import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../screens/navigation/nav_sidebar.dart';
import '../theme/app_colors.dart' as app_colors;
import '../widgets/bro_ambient_background.dart';
import '../widgets/home_nav_bar.dart';
import 'app_destinations.dart';
import 'dock_visibility_controller.dart';
import 'navigation_controller.dart';
import 'swipe_navigation_coordinator.dart';

/// The only primary navigation chrome in authenticated branches. Screens may
/// own their headers and feature controls, but never another primary nav bar.
class AppNavigationShell extends StatefulWidget {
  const AppNavigationShell({super.key, required this.navigationShell});
  final StatefulNavigationShell navigationShell;

  @override
  State<AppNavigationShell> createState() => _AppNavigationShellState();
}

class _AppNavigationShellState extends State<AppNavigationShell> {
  final _visibility = DockVisibilityController();
  int? _lastIndex;
  bool? _lastPrimaryRoot;

  @override
  void dispose() {
    _visibility.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = GoRouter.of(context);
    return LayoutBuilder(builder: (context, constraints) => ListenableBuilder(
      listenable: router.routerDelegate,
      builder: (context, _) {
        final location = NavigationController.locationOf(router);
        final index = widget.navigationShell.currentIndex;
        final primaryRoot = AppNav.isPrimaryRoot(location);
        if (_lastIndex != index || _lastPrimaryRoot != primaryRoot) {
          _lastIndex = index;
          _lastPrimaryRoot = primaryRoot;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _visibility.reset();
          });
        }
        final viewportWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth : MediaQuery.sizeOf(context).width;
        final compact = viewportWidth < app_colors.adaptiveBreakpoint;
        final autoCompactRail = viewportWidth < 1360;
        final theme = Theme.of(context);
        final screenType = location.startsWith('/chat/')
            ? BroAmbientScreenType.conversation
            : BroAmbientBackground.forDestination(index);

        return AppNavigationScope(
          shell: widget.navigationShell,
          location: location,
          visibility: _visibility,
          viewportWidth: viewportWidth,
          child: Theme(
            data: theme.copyWith(
              scaffoldBackgroundColor: Colors.transparent,
              appBarTheme: theme.appBarTheme.copyWith(
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
              ),
            ),
            child: BroAmbientBackground(
              screenType: screenType,
              child: SwipeNavigationCoordinator(
                currentIndex: index,
                count: AppNav.count,
                enabled: compact && primaryRoot,
                onDestinationSelected: (next) {
                  if (next == index) return;
                  _visibility.reset();
                  widget.navigationShell.goBranch(next);
                },
                child: Scaffold(
                  backgroundColor: Colors.transparent,
                  bottomNavigationBar: compact && primaryRoot
                      ? HomeNavBar(index: index, visibility: _visibility)
                      : null,
                  body: Row(
                    children: [
                      if (!compact) NavSidebar(compact: autoCompactRail, collapsible: true),
                      Expanded(
                        key: const ValueKey('navigation-content'),
                        child: DockScrollObserver(controller: _visibility,
                          enabled: compact && primaryRoot, child: widget.navigationShell),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ));
  }
}
