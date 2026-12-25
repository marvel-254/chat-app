import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../services/supabase.dart';
import '../../ui/motion.dart';
import '../../widgets/bro_nav_icons.dart';

class NavSidebar extends StatefulWidget {
  const NavSidebar({
    super.key,
    this.compact = false,
    this.collapsible = false,
  });

  /// Renders a narrow 76 px icon-and-label rail for tablet widths.
  final bool compact;

  /// When true, a rail toggle lets the user collapse/expand the sidebar.
  final bool collapsible;

  static String _currentEmail() {
    try {
      return Supa.currentUser?.email ?? '';
    } catch (_) {
      return '';
    }
  }

  @override
  State<NavSidebar> createState() => _NavSidebarState();
}

class _NavSidebarState extends State<NavSidebar> {
  late bool _collapsed = widget.compact;

  @override
  void didUpdateWidget(covariant NavSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.compact != oldWidget.compact) {
      _collapsed = widget.compact;
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = _collapsed;
    final location = GoRouter.maybeOf(context)
            ?.routerDelegate
            .currentConfiguration
            .uri
            .path ??
        '';
    final email = NavSidebar._currentEmail();
    final initial = email.isNotEmpty ? email[0].toUpperCase() : '?';

    void go(String route) => GoRouter.maybeOf(context)?.go(route);

    final items = <({
      BroNavIconData icon,
      BroNavIconData selectedIcon,
      String label,
      bool selected,
      String route
    })>[
      (
        icon: BroNavIcons.chats,
        selectedIcon: BroNavIcons.chatsFilled,
        label: 'Chats',
        selected: location.startsWith('/conversations') ||
            location.startsWith('/chat'),
        route: '/conversations',
      ),
      (
        icon: BroNavIcons.groups,
        selectedIcon: BroNavIcons.groupsFilled,
        label: 'Groups',
        selected: location.startsWith('/groups'),
        route: '/groups',
      ),
      (
        icon: BroNavIcons.posts,
        selectedIcon: BroNavIcons.postsFilled,
        label: 'Posts',
        selected: location.startsWith('/posts'),
        route: '/posts',
      ),
      (
        icon: BroNavIcons.calls,
        selectedIcon: BroNavIcons.callsFilled,
        label: 'Calls',
        selected: location.startsWith('/recent-calls'),
        route: '/recent-calls',
      ),
      (
        icon: BroNavIcons.updates,
        selectedIcon: BroNavIcons.updatesFilled,
        label: 'Updates',
        selected: location.startsWith('/status'),
        route: '/status',
      ),
      (
        icon: BroNavIcons.notifications,
        selectedIcon: BroNavIcons.notificationsFilled,
        label: 'Notifications',
        selected: location.startsWith('/notifications'),
        route: '/notifications',
      ),
      (
        icon: BroNavIcons.settings,
        selectedIcon: BroNavIcons.settingsFilled,
        label: 'Settings',
        selected: location.startsWith('/settings'),
        route: '/settings',
      ),
    ];

    return Container(
      width: compact ? 76 : 240,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          right: BorderSide(
              color: Theme.of(context).colorScheme.outline, width: 1),
        ),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                compact ? 12 : 16,
                20,
                compact ? 12 : 16,
                18,
              ),
              child: Row(
                mainAxisAlignment: compact
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Image.asset(
                      'assets/images/bro_logo.png',
                      width: 28,
                      height: 28,
                      gaplessPlayback: true,
                      errorBuilder: (_, __, ___) => Icon(
                        Icons.flash_on,
                        color: Theme.of(context).colorScheme.primary,
                        size: 22,
                      ),
                    ),
                  ),
                  if (!compact) ...[
                    const SizedBox(width: 10),
                    Text(
                      'BRO',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Divider(color: Theme.of(context).colorScheme.outline, height: 1),
            if (widget.collapsible)
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => setState(() => _collapsed = !_collapsed),
                  borderRadius: BorderRadius.circular(8),
                  child: Tooltip(
                    message:
                        compact ? 'Expand navigation' : 'Collapse navigation',
                    child: SizedBox(
                      height: 34,
                      child: Row(
                        mainAxisAlignment: compact
                            ? MainAxisAlignment.center
                            : MainAxisAlignment.start,
                        children: [
                          if (!compact) const SizedBox(width: 16),
                          Icon(
                            compact
                                ? Icons.chevron_right_rounded
                                : Icons.chevron_left_rounded,
                            size: 18,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                          if (!compact) ...[
                            const SizedBox(width: 8),
                            Text(
                              'Collapse',
                              style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                // Keep the rail from overflowing short viewports: the nav
                // items scroll instead of pushing the user card off-screen.
                children: [
                  for (final item in items)
                    NavItem(
                      icon: item.icon,
                      selectedIcon: item.selectedIcon,
                      label: item.label,
                      selected: item.selected,
                      compact: compact,
                      onTap: () => go(item.route),
                    ),
                ],
              ),
            ),
            Divider(color: Theme.of(context).colorScheme.outline, height: 1),
            Padding(
              padding: EdgeInsets.all(compact ? 10 : 12),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 0 : 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: Theme.of(context)
                        .colorScheme
                        .outline
                        .withValues(alpha: 0.2),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: compact
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Center(
                        child: Text(
                          initial,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                    if (!compact) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          email,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class NavItem extends StatelessWidget {
  const NavItem({
    super.key,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.compact = false,
  });

  final BroNavIconData icon;
  final BroNavIconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Padding(
          padding:
              EdgeInsets.symmetric(horizontal: compact ? 6 : 8, vertical: 2),
          child: PressScale(
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 4 : 12,
                vertical: compact ? 8 : 10,
              ),
              decoration: BoxDecoration(
                color: selected
                    ? Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.12)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: selected
                      ? Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.25)
                      : Colors.transparent,
                  width: 1,
                ),
              ),
              child: compact
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        BroNavIcon(
                          selected ? selectedIcon : icon,
                          size: 20,
                          color: color,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: color,
                            fontWeight:
                                selected ? FontWeight.w600 : FontWeight.w500,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        BroNavIcon(
                          selected ? selectedIcon : icon,
                          size: 18,
                          color: color,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          label,
                          style: TextStyle(
                            color: color,
                            fontWeight:
                                selected ? FontWeight.w600 : FontWeight.w500,
                            fontSize: 13,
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
