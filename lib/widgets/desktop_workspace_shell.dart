import 'package:flutter/material.dart';

import '../screens/navigation/nav_sidebar.dart';
import '../theme/app_colors.dart' as app_colors;
import '../ui/motion.dart';
import 'responsive_app_shell.dart';

/// Three-pane workspace for wide desktop windows: collapsible nav rail, an
/// adaptive 260–360 px list pane, and an expanded detail pane. Narrow windows
/// never build this.
class DesktopWorkspaceShell extends StatelessWidget {
  const DesktopWorkspaceShell({
    super.key,
    required this.navIndex,
    required this.listPane,
    required this.detailPane,
    this.listTitle,
    this.listActions = const <Widget>[],
    this.detailTitle,
    this.detailSubtitle,
    this.detailActions = const <Widget>[],
    this.detailPaneKey,
    this.showDetailHeader = true,
  });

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

  static const double minListPaneWidth = 260;
  static const double maxListPaneWidth = 360;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final autoCompactRail = constraints.maxWidth < 1360;
        final navWidth = autoCompactRail ? 76.0 : 240.0;
        final listPaneWidth = ((constraints.maxWidth - navWidth) * 0.30)
            .clamp(minListPaneWidth, maxListPaneWidth);

        return Scaffold(
          backgroundColor: app_colors.bg,
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NavSidebar(
                compact: autoCompactRail,
                collapsible: true,
              ),
              SizedBox(
                width: listPaneWidth,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: app_colors.surfaceLow,
                    border: Border(
                      right: BorderSide(color: app_colors.border, width: 1),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (listTitle != null)
                        WorkspaceHeader(
                          title: listTitle!,
                          subtitle: null,
                          actions: listActions,
                          horizontalPadding: 16,
                        ),
                      Expanded(child: listPane),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (showDetailHeader && detailTitle != null)
                      WorkspaceHeader(
                        title: detailTitle!,
                        subtitle: detailSubtitle,
                        actions: detailActions,
                        horizontalPadding: 24,
                      ),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: reduceMotionOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: animation.drive(
                              Tween<Offset>(
                                begin: const Offset(0.02, 0),
                                end: Offset.zero,
                              ),
                            ),
                            child: child,
                          ),
                        ),
                        child: KeyedSubtree(
                          key: detailPaneKey,
                          child: detailPane,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
