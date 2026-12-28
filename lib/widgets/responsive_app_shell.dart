import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../navigation/app_destinations.dart';
import '../navigation/navigation_controller.dart';
import '../screens/navigation/nav_sidebar.dart';
import '../theme/app_colors.dart' as app_colors;
import 'bro_ambient_background.dart';
import 'bro_glass_surface.dart';
import 'bro_window_light.dart';
import 'home_nav_bar.dart';
import 'notification_action.dart';

/// Responsive screen layout. When hosted by [AppNavigationShell], this owns
/// only the screen header/body; the persistent shell owns navigation once.
class ResponsiveAppShell extends StatelessWidget {
  const ResponsiveAppShell({
    super.key,
    required this.title,
    required this.body,
    required this.navIndex,
    this.subtitle,
    this.actions = const <Widget>[],
    this.floatingActionButton,
    this.leading,
    this.showBottomNavigation = true,
    this.showNotifications,
    this.backgroundColor,
    this.ambientScreenType,
    this.contentPadding,
    this.contentMaxWidth,
    this.ambientEnabled = true,
    this.ambientTexture = true,
  });

  final String title;
  final String? subtitle;
  final int navIndex;
  final Widget body;
  final List<Widget> actions;
  final Widget? floatingActionButton;
  final Widget? leading;
  final bool showBottomNavigation;
  final bool? showNotifications;
  final Color? backgroundColor;
  final BroAmbientScreenType? ambientScreenType;
  final EdgeInsetsGeometry? contentPadding;
  final double? contentMaxWidth;
  final bool ambientEnabled;
  final bool ambientTexture;

  @override
  Widget build(BuildContext context) {
    final scope = AppNavigationScope.maybeOf(context);
    return LayoutBuilder(builder: (context, constraints) => _build(
      context, scope, scope?.viewportWidth ?? (constraints.maxWidth.isFinite
        ? constraints.maxWidth : MediaQuery.sizeOf(context).width)));
  }

  Widget _build(BuildContext context, AppNavigationScope? scope, double width) {
    final standalone = scope == null;
    final route = NavigationController.locationOf(GoRouter.maybeOf(context));
    final selected = route.isEmpty ? navIndex : AppNav.indexForLocation(route) ?? navIndex;
    final size = app_colors.screenSizeClassForWidth(width);
    final compact = size == app_colors.ScreenSizeClass.compact;
    final tablet = size == app_colors.ScreenSizeClass.tablet;
    final notifications = showNotifications ?? showBottomNavigation;
    final effectiveActions = <Widget>[
      ...actions,
      if (notifications && !actions.any((action) => action is NotificationAction))
        const NotificationAction(),
    ];

    final scaffold = compact
        ? Scaffold(
            backgroundColor: backgroundColor ?? Colors.transparent,
            appBar: AppBar(
              leading: leading,
              title: Text(title),
              actions: effectiveActions,
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              flexibleSpace: const BroGlassSurface(
                borderRadius: 0,
                borderWidth: 0,
                blurSigma: 18,
                opacity: 0.72,
                enableShadow: false,
              ),
            ),
            body: body,
            floatingActionButton: floatingActionButton,
            bottomNavigationBar: standalone && showBottomNavigation
                ? HomeNavBar(index: selected)
                : null,
          )
        : Scaffold(
            backgroundColor: backgroundColor ?? Colors.transparent,
            body: Row(
              children: [
                if (standalone)
                  NavSidebar(compact: tablet, collapsible: !tablet),
                Expanded(
                  child: Column(
                    children: [
                      WorkspaceHeader(
                        leading: leading,
                        title: title,
                        subtitle: subtitle,
                        actions: effectiveActions,
                        horizontalPadding: tablet ? 16 : 24,
                      ),
                      Expanded(
                        child: Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: contentMaxWidth ?? (tablet ? 860 : 1180)),
                            child: Padding(
                              padding: contentPadding ?? (tablet
                                  ? const EdgeInsets.fromLTRB(16, 0, 16, 16)
                                  : const EdgeInsets.fromLTRB(24, 0, 24, 24)),
                              child: tablet
                                  ? body
                                  : BroGlassSurface(
                                      opacity: 0.38,
                                      blurSigma:
                                          app_colors.BroAmbientTokens.desktopGlassBlur,
                                      borderRadius: 24,
                                      fallbackOpacity: 0.96,
                                      enableShadow: false,
                                      padding: const EdgeInsets.all(12),
                                      child: body,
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

    if (!standalone) return scaffold;
    if (!ambientEnabled) return BroWindowLight(child: scaffold);
    return BroAmbientBackground(
      screenType: ambientScreenType ?? BroAmbientBackground.forDestination(navIndex),
      textureEnabled: ambientTexture,
      child: scaffold,
    );
  }
}

/// Compatibility name for older callers; it now renders the supplied body.
class BroAmbientShell extends ResponsiveAppShell {
  const BroAmbientShell({super.key, required super.title, required super.body,
    required super.navIndex, super.subtitle, super.actions, super.floatingActionButton,
    super.leading, super.showBottomNavigation, super.backgroundColor, super.ambientScreenType});
}

class WorkspaceHeader extends StatelessWidget {
  const WorkspaceHeader({super.key, required this.title, required this.subtitle,
    required this.actions, this.leading, this.horizontalPadding = 24,
    this.showNotifications = false});

  final Widget? leading;
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final double horizontalPadding;
  final bool showNotifications;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final effectiveActions = <Widget>[
      ...actions,
      if (showNotifications && !actions.any((action) => action is NotificationAction))
        const NotificationAction(),
    ];
    return BroGlassSurface(
      borderRadius: 0,
      borderWidth: 0,
      enableShadow: false,
      blurSigma: app_colors.BroAmbientTokens.desktopGlassBlur,
      opacity: 0.52,
      child: Container(
        constraints: const BoxConstraints(minHeight: 68),
        padding: EdgeInsets.symmetric(horizontal: horizontalPadding, vertical: 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: theme.colorScheme.outline.withValues(alpha: 0.28))),
        ),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 8)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    )),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.3)),
                  ],
                ],
              ),
            ),
            if (effectiveActions.isNotEmpty)
              Row(mainAxisSize: MainAxisSize.min, children: effectiveActions),
          ],
        ),
      ),
    );
  }
}
