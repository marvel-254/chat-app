import 'package:flutter/material.dart';

import '../navigation/navigation_controller.dart';
import '../screens/navigation/nav_sidebar.dart';
import '../theme/app_colors.dart' as app_colors;
import '../ui/motion.dart';
import 'bro_ambient_background.dart';
import 'bro_glass_surface.dart';
import 'bro_window_light.dart';
import 'responsive_app_shell.dart';

/// Wide workspace: one navigation rail, an adaptive list, and detail pane.
class DesktopWorkspaceShell extends StatelessWidget {
  const DesktopWorkspaceShell({super.key, required this.navIndex,
    required this.listPane, required this.detailPane, this.listTitle,
    this.ambientEnabled = true,
    this.ambientTexture = true,
    this.listActions = const <Widget>[], this.detailTitle, this.detailSubtitle,
    this.detailActions = const <Widget>[], this.detailPaneKey, this.showDetailHeader = true});

  final int navIndex;
  final Widget listPane;
  final Widget detailPane;
  final String? listTitle;
  final List<Widget> listActions;
  final String? detailTitle;
  final String? detailSubtitle;
  final List<Widget> detailActions;
  final Key? detailPaneKey;
  final bool showDetailHeader;
  final bool ambientEnabled;
  final bool ambientTexture;

  static const double minListPaneWidth = 260;
  static const double maxListPaneWidth = 360;

  @override
  Widget build(BuildContext context) {
    final standalone = AppNavigationScope.maybeOf(context) == null;
    return LayoutBuilder(builder: (context, constraints) {
      final autoCompactRail = constraints.maxWidth < 1360;
      final navWidth = standalone ? (autoCompactRail ? 76.0 : 240.0) : 0.0;
      final listWidth = ((constraints.maxWidth - navWidth) * 0.30)
          .clamp(minListPaneWidth, maxListPaneWidth);
      final scheme = Theme.of(context).colorScheme;
      final scaffold = Scaffold(
        backgroundColor: Colors.transparent,
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (standalone) NavSidebar(compact: autoCompactRail, collapsible: true),
            SizedBox(
              width: listWidth,
              child: BroGlassSurface(
                color: scheme.surface,
                opacity: 0.66,
                blurSigma: app_colors.BroAmbientTokens.desktopGlassBlur,
                borderRadius: 0,
                borderWidth: 0,
                enableShadow: false,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(right: BorderSide(color: scheme.outline.withValues(alpha: 0.35))),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (listTitle != null)
                        WorkspaceHeader(title: listTitle!, subtitle: null, actions: listActions,
                          horizontalPadding: 16, showNotifications: true),
                      Expanded(child: listPane),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showDetailHeader && detailTitle != null)
                    WorkspaceHeader(title: detailTitle!, subtitle: detailSubtitle,
                      actions: detailActions, horizontalPadding: 24),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: reduceMotionOf(context) ? Duration.zero : const Duration(milliseconds: 220),
                      switchInCurve: MotionTokens.entranceEasing,
                      switchOutCurve: MotionTokens.exitEasing,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(position: animation.drive(Tween<Offset>(
                          begin: const Offset(0.02, 0), end: Offset.zero)), child: child),
                      ),
                      child: KeyedSubtree(
                        key: detailPaneKey,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: BroGlassSurface(
                            opacity: 0.34,
                            blurSigma:
                                app_colors.BroAmbientTokens.desktopGlassBlur,
                            borderRadius: 24,
                            fallbackOpacity: 0.96,
                            enableShadow: false,
                            child: detailPane,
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
      );
      if (!standalone) return scaffold;
      if (!ambientEnabled) return BroWindowLight(child: scaffold);
      return BroAmbientBackground(
        screenType: BroAmbientBackground.forDestination(navIndex),
        textureEnabled: ambientTexture,
        child: scaffold,
      );
    });
  }
}
