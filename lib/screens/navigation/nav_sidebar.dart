import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../navigation/app_destinations.dart';
import '../../navigation/navigation_controller.dart';
import '../../services/nav_badges.dart';
import '../../services/supabase.dart';
import '../../theme/app_colors.dart' as app_colors;
import '../../ui/motion.dart';
import '../../widgets/bro_glass_surface.dart';
import '../../widgets/bro_nav_icons.dart';

class NavSidebar extends StatefulWidget {
  const NavSidebar({super.key, this.compact = false, this.collapsible = false});

  final bool compact;
  final bool collapsible;

  static String _currentEmail() {
    try { return Supa.currentUser?.email ?? ''; } catch (_) { return ''; }
  }

  @override
  State<NavSidebar> createState() => _NavSidebarState();
}

class _NavSidebarState extends State<NavSidebar> {
  late bool _collapsed = widget.compact;

  @override
  void initState() {
    super.initState();
    NavBadges.instance.start();
  }

  @override
  void didUpdateWidget(covariant NavSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.compact != oldWidget.compact) _collapsed = widget.compact;
  }

  @override
  Widget build(BuildContext context) {
    final compact = _collapsed;
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final location = NavigationController.locationOf(GoRouter.maybeOf(context));
    final selected = AppNav.indexForLocation(location) ?? AppNavigationScope.maybeOf(context)?.index ??
        (location.isEmpty ? AppNav.chats : null);
    final email = NavSidebar._currentEmail();
    final initial = email.isNotEmpty ? email[0].toUpperCase() : '?';

    return SizedBox(
      width: compact ? app_colors.BroAmbientTokens.railWidth : app_colors.BroAmbientTokens.sidebarWidth,
      child: Padding(
        padding: EdgeInsets.all(compact ? 8 : 12),
        child: BroGlassSurface(
        borderRadius: 24,
        borderWidth: 0,
        enableBlur: true,
        opacity: compact ? 0.58 : 0.62,
        blurSigma: app_colors.BroAmbientTokens.desktopGlassBlur,
        fallbackOpacity: 0.96,
        enableShadow: true,
        shadowIntensity: 0.30,
        color: dark ? const Color(0xFF141821) : scheme.surface,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: scheme.outline.withValues(alpha: 0.20)),
          ),
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(compact ? 12 : 16, 20, compact ? 12 : 16, 18),
                  child: Row(
                    mainAxisAlignment: compact ? MainAxisAlignment.center : MainAxisAlignment.start,
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(color: scheme.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                        child: Image.asset('assets/images/bro_logo.png', width: 28, height: 28,
                          gaplessPlayback: true,
                          errorBuilder: (_, __, ___) => Icon(PhosphorIconsRegular.chats, color: scheme.primary, size: 22)),
                      ),
                      if (!compact) ...[
                        const SizedBox(width: 10),
                        Text('BRO', style: TextStyle(color: scheme.onSurface, fontSize: 18,
                          fontWeight: FontWeight.w800, letterSpacing: 0.8)),
                      ],
                    ],
                  ),
                ),
                Divider(color: scheme.outline.withValues(alpha: 0.30), height: 1),
                if (widget.collapsible)
                  Tooltip(
                    message: compact ? 'Expand navigation' : 'Collapse navigation',
                    child: InkWell(
                      onTap: () => setState(() => _collapsed = !_collapsed),
                      child: SizedBox(height: 40, child: Row(
                        mainAxisAlignment: compact ? MainAxisAlignment.center : MainAxisAlignment.start,
                        children: [
                          if (!compact) const SizedBox(width: 16),
                          Icon(compact ? PhosphorIconsRegular.caretRight : PhosphorIconsRegular.caretLeft,
                            size: 18, color: scheme.onSurfaceVariant),
                          if (!compact) ...[
                            const SizedBox(width: 8),
                            Text('Collapse', style: TextStyle(color: scheme.onSurfaceVariant,
                              fontSize: 12, fontWeight: FontWeight.w600)),
                          ],
                        ],
                      )),
                    ),
                  ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListenableBuilder(
                    listenable: NavBadges.instance,
                    builder: (context, _) => ListView(
                      padding: EdgeInsets.zero,
                      children: [
                        for (final destination in AppNav.destinations)
                          NavItem(
                            icon: destination.icon,
                            selectedIcon: destination.selectedIcon,
                            label: destination.label,
                            selected: selected == destination.index,
                            compact: compact,
                            badge: switch (destination.index) {
                              AppNav.chats => NavBadges.instance.data.unreadChats,
                              AppNav.groups => NavBadges.instance.data.pendingGroupInvites,
                              AppNav.calls => NavBadges.instance.data.missedCalls,
                              _ => 0,
                            },
                            onTap: () => NavigationController.select(context, destination.index),
                          ),
                        const SizedBox(height: 10),
                        NavItem(
                          icon: BroNavIcons.settings,
                          selectedIcon: BroNavIcons.settingsFilled,
                          label: 'Settings',
                          selected: location.startsWith(AppNav.settingsRoute),
                          compact: compact,
                          onTap: () => NavigationController.openSettings(context),
                        ),
                      ],
                    ),
                  ),
                ),
                Divider(color: scheme.outline.withValues(alpha: 0.30), height: 1),
                Padding(
                  padding: EdgeInsets.all(compact ? 10 : 12),
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 10, vertical: 8),
                    decoration: BoxDecoration(color: scheme.surfaceContainerHighest.withValues(alpha: 0.38),
                      borderRadius: BorderRadius.circular(10), border: Border.all(color: scheme.outline.withValues(alpha: 0.2))),
                    child: Row(
                      mainAxisAlignment: compact ? MainAxisAlignment.center : MainAxisAlignment.start,
                      children: [
                        Container(width: 28, height: 28,
                          decoration: BoxDecoration(color: scheme.primary.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
                          child: Center(child: Text(initial, style: TextStyle(color: scheme.primary,
                            fontWeight: FontWeight.w700, fontSize: 12)))),
                        if (!compact) ...[
                          const SizedBox(width: 8),
                          Expanded(child: Text(email, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: scheme.onSurface, fontSize: 11, fontWeight: FontWeight.w600, height: 1.2))),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }
}

class NavItem extends StatelessWidget {
  const NavItem({super.key, required this.icon, required this.selectedIcon,
    required this.label, required this.selected, required this.onTap,
    this.compact = false, this.badge = 0});

  final BroNavIconData icon;
  final BroNavIconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.onPrimary : scheme.onSurfaceVariant;
    final iconWidget = BroNavIcon(selected ? selectedIcon : icon, size: 21, color: color);
    return Semantics(
      button: true,
      enabled: true,
      focusable: true,
      selected: selected,
      label: badge > 0 ? '$label, $badge unread' : label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 8, vertical: 2),
          child: Tooltip(
            message: label,
            child: PressScale(
              onTap: onTap,
              child: AnimatedContainer(
                duration: reduceMotionOf(context) ? Duration.zero : const Duration(milliseconds: 180),
                padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 12, vertical: compact ? 8 : 10),
                constraints: const BoxConstraints(minHeight: 48),
                decoration: BoxDecoration(
                  color: selected
                      ? scheme.primary.withValues(alpha: 0.90)
                      : scheme.surface.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selected
                        ? scheme.primary.withValues(alpha: 0.42)
                        : scheme.outline.withValues(alpha: 0.10),
                  ),
                ),
                child: compact
                    ? Column(mainAxisSize: MainAxisSize.min, children: [
                        if (badge > 0) Badge(label: Text(badge > 99 ? '99+' : '$badge'), child: iconWidget) else iconWidget,
                        const SizedBox(height: 4),
                        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: color, fontWeight: selected ? FontWeight.w700 : FontWeight.w500, fontSize: 10)),
                      ])
                    : Row(children: [
                        if (badge > 0) Badge(label: Text(badge > 99 ? '99+' : '$badge'), child: iconWidget) else iconWidget,
                        const SizedBox(width: 10),
                        Expanded(child: Text(label, style: TextStyle(color: color,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500, fontSize: 13))),
                      ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
