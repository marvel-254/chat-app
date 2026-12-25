import 'package:flutter/material.dart';
import '../theme/app_colors.dart' as app_colors;
import 'home_nav_bar.dart';
import '../widgets/bro_ambient_background.dart';
import '../screens/navigation/nav_sidebar.dart';

/// Screen type resolver for ambient background configuration.
ScreenType _screenTypeForNavIndex(int navIndex, BuildContext context) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  // Map nav indices to screen types
  // 0 = Chats, 1 = Groups, 2 = Posts, 3 = Calls, 4 = Updates
  switch (navIndex) {
    case 0:
      return ScreenType.chats;
    case 1:
      return ScreenType.groups;
    case 2:
      return ScreenType.posts;
    case 3:
      return ScreenType.calls;
    case 4:
      return ScreenType.updates;
    default:
      return ScreenType.chats;
  }
}

/// Scheduler-based reduced motion check.
bool _reducedMotionOf(BuildContext context) {
  final platformDispatcher = SchedulerBinding.instance.platformDispatcher;
  return platformDispatcher.reduceMotion ?? false;
}

/// Premium ambient background system for BRO surfaces.
///
/// Applies four-layer ambient design across all screen sizes and layouts.
/// Uses [BroAmbientBackground] beneath the content area, with screen-specific
/// configurations that preserve readability and support the glassmorphic UI.
class BroAmbientShell extends StatelessWidget {
  /// Creates an ambient shell widget.
  ///
  /// [title] and [subtitle] are displayed in the workspace header when applicable.
  /// [body] is the main content widget for the current screen.
  /// [navIndex] maps to a [ScreenType] for ambient configuration.
  /// [showBottomNavigation] controls whether the bottom dock is visible.
  const BroAmbientShell({
    super.key,
    required this.title,
    required this.body,
    required this.navIndex,
    this.subtitle,
    this.actions = const <Widget>[],
    this.floatingActionButton,
    this.leading,
    this.showBottomNavigation = true,
    this.backgroundColor,
  });

  final String title;
  final String? subtitle;
  final int navIndex;
  final Widget body;
  final List<Widget> actions;
  final Widget? floatingActionButton;
  final Widget? leading;
  final bool showBottomNavigation;
  final Color? backgroundColor;

  ScreenType _getScreenType() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Map nav indices to screen types
    // 0 = Chats, 1 = Groups, 2 = Posts, 3 = Calls, 4 = Updates
    switch (navIndex) {
      case 0:
        return ScreenType.chats;
      case 1:
        return ScreenType.groups;
      case 2:
        return ScreenType.posts;
      case 3:
        return ScreenType.calls;
      case 4:
        return ScreenType.updates;
      default:
        return ScreenType.chats;
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenType = _getScreenType();
    final reducedMotion = _reducedMotionOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = backgroundColor ??
        (isDark
            ? app_colors.BroAmbientTokens.baseSurfaceDark
            : app_colors.BroAmbientTokens.baseSurfaceLight);

    return LayoutBuilder(
      builder: (context, constraints) {
        final sizeClass =
            app_colors.screenSizeClassForWidth(constraints.maxWidth);
        if (sizeClass == app_colors.ScreenSizeClass.compact) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              leading: leading,
              title: Text(title),
              actions: actions,
            ),
            body: Column(
              children: [
                Expanded(
                  child: BroAmbientBackground(
                    screenType: screenType,
                    reducedMotion: reducedMotion,
                  ),
                ),
              ],
            ),
            floatingActionButton: floatingActionButton,
            bottomNavigationBar:
                showBottomNavigation ? HomeNavBar(index: navIndex) : null,
          );
        }

        final isTablet = sizeClass == app_colors.ScreenSizeClass.tablet;
        final contentMaxWidth = isTablet ? 860.0 : 1180.0;
        final contentPadding = isTablet
            ? const EdgeInsets.fromLTRB(16, 0, 16, 16)
            : const EdgeInsets.fromLTRB(24, 0, 24, 24);

        return Scaffold(
          backgroundColor: Colors.transparent,
          body: Row(
            children: [
              NavSidebar(compact: isTablet, collapsible: !isTablet),
              Expanded(
                child: Column(
                  children: [
                    WorkspaceHeader(
                      leading: leading,
                      title: title,
                      subtitle: subtitle,
                      actions: actions,
                      horizontalPadding: isTablet ? 16 : 24,
                    ),
                    Expanded(
                      child: Center(
                        child: ConstrainedBox(
                          constraints:
                              BoxConstraints(maxWidth: contentMaxWidth),
                          child: SizedBox.expand(
                            child: Padding(
                              padding: contentPadding,
                              // Ambient background wraps the content area
                              child: BroAmbientBackground(
                                screenType: screenType,
                                reducedMotion: reducedMotion,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          floatingActionButton: floatingActionButton,
        );
      },
    );
  }
}

class WorkspaceHeader extends StatelessWidget {
  const WorkspaceHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.actions,
    this.leading,
    this.horizontalPadding = 24,
  });

  final Widget? leading;
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 68),
      padding:
          EdgeInsets.symmetric(horizontal: horizontalPadding, vertical: 12),
      decoration: BoxDecoration(
        color: app_colors.bg,
        border: Border(
          bottom: BorderSide(
            color: app_colors.border.withValues(alpha: 0.28),
          ),
        ),
      ),
      child: Row(
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: app_colors.text,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.1,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: const TextStyle(
                      color: app_colors.muted,
                      fontSize: 12,
                      height: 1.3,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (actions.isNotEmpty)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: actions,
            ),
        ],
      ),
    );
  }
}
