import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../navigation/app_destinations.dart';
import '../ui/motion.dart';
import 'bro_nav_icons.dart';

/// A destination item shown in [BroGlassDock].
class BroDockDestination {
  const BroDockDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.route,
    this.badgeCount = 0,
  });

  final String label;
  final BroNavIconData icon;
  final BroNavIconData selectedIcon;
  final String route;
  final int badgeCount;
}

/// A floating translucent "glass" bottom dock for compact Android widths.
///
/// Design goals:
/// - Dark-first, translucent surface with restrained (28px sigma) backdrop
///   blur so the dock feels embedded in the UI rather than bolted on.
/// - 1px hairline border + soft ambient shadow: controlled elevation.
/// - Premium pill geometry (28px radius) with an animated active pill that
///   slides between destinations instead of hard state swaps.
/// - Haptic tick on selection, icon scale-pop on activation.
/// - Fully honors reduced motion: indicator snaps, no loops, no pop.
/// - Safe-area aware: reserves the system nav-bar inset without adding a
///   solid strip, keeping the immersive look under gesture navigation.
class BroGlassDock extends StatefulWidget {
  const BroGlassDock({
    super.key,
    required this.destinations,
    required this.currentIndex,
    required this.onDestinationSelected,
    this.reduceMotion = false,
  });

  final List<BroDockDestination> destinations;
  final int currentIndex;
  final ValueChanged<int> onDestinationSelected;
  final bool reduceMotion;

  /// Builds the default BRO destination set (Chats/Groups/Calls/Updates).
  static List<BroDockDestination> defaultDestinations({
    required int unreadChats,
    required int groupBadge,
    required int callBadge,
    required int updateBadge,
  }) =>
      [
        BroDockDestination(
          label: 'Chats',
          icon: BroNavIcons.chats,
          selectedIcon: BroNavIcons.chatsFilled,
          route: AppNav.chatsRoute,
          badgeCount: unreadChats,
        ),
        BroDockDestination(
          label: 'Groups',
          icon: BroNavIcons.groups,
          selectedIcon: BroNavIcons.groupsFilled,
          route: AppNav.groupsRoute,
          badgeCount: groupBadge,
        ),
        BroDockDestination(
          label: 'Calls',
          icon: BroNavIcons.calls,
          selectedIcon: BroNavIcons.callsFilled,
          route: AppNav.callsRoute,
          badgeCount: callBadge,
        ),
        BroDockDestination(
          label: 'Updates',
          icon: BroNavIcons.updates,
          selectedIcon: BroNavIcons.updatesFilled,
          route: AppNav.statusRoute,
          badgeCount: updateBadge,
        ),
      ];

  @override
  State<BroGlassDock> createState() => _BroGlassDockState();
}

class _BroGlassDockState extends State<BroGlassDock>
    with SingleTickerProviderStateMixin {
  late AnimationController _indicator;

  @override
  void initState() {
    super.initState();
    _indicator = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      value: widget.currentIndex.toDouble(),
    );
  }

  @override
  void didUpdateWidget(covariant BroGlassDock old) {
    super.didUpdateWidget(old);
    if (old.currentIndex != widget.currentIndex) {
      final from = _indicator.value;
      final to = widget.currentIndex.toDouble();
      if (widget.reduceMotion ||
          MediaQuery.maybeOf(context)?.disableAnimations == true) {
        _indicator.value = to;
      } else {
        _indicator.animateWith(
          SpringSimulation(
            MotionTokens.spring,
            from,
            to,
            (to - from) * 6, // a touch of directional velocity for life.
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _indicator.dispose();
    super.dispose();
  }

  void _select(int index) {
    if (index == widget.currentIndex) return;
    if (!widget.reduceMotion) {
      HapticFeedback.selectionClick();
    }
    widget.onDestinationSelected(index);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final highContrast = MediaQuery.maybeOf(context)?.highContrast ?? false;

    // Glass palette: dark-first, but light theme gets its own tint.
    final surfaceColor = isDark
        ? const Color(0xFF14151B).withValues(alpha: highContrast ? .92 : .74)
        : Colors.white.withValues(alpha: highContrast ? .95 : .78);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: highContrast ? .5 : .10)
        : Colors.black.withValues(alpha: highContrast ? .4 : .08);
    final shadowColor = Colors.black.withValues(alpha: isDark ? .45 : .16);

    final media = MediaQuery.of(context);

    // Keyboard-aware: while the keyboard is open the dock retreats so it
    // never fights the composer for space.
    final keyboardOpen = media.viewInsets.bottom > 24;
    final visibleHeight = keyboardOpen ? 0.0 : null;

    // SafeArea keeps the pill above the system navigation bar (gesture or
    // three-button) so the translucent dock never sits under the OS chrome;
    // Scaffold accounts for the reserved bar height so content never
    // overlaps the dock.
    return SafeArea(
      top: false,
      child: AnimatedSlide(
        duration: Duration(milliseconds: widget.reduceMotion ? 0 : 240),
        curve: Curves.easeOutCubic,
        offset: Offset(0, keyboardOpen ? 1.1 : 0),
        child: AnimatedOpacity(
          duration: Duration(milliseconds: widget.reduceMotion ? 0 : 180),
          opacity: keyboardOpen ? 0 : 1,
          child: AnimatedContainer(
              duration:
                  Duration(milliseconds: widget.reduceMotion ? 0 : 200),
              height: visibleHeight,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: BackdropFilter(
                  // Restrained blur: legible frosted glass without tanking
                  // low-end GPU frame budgets.
                  filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                  child: Container(
                    decoration: BoxDecoration(
                      color: surfaceColor,
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(color: borderColor, width: 1),
                      boxShadow: [
                        BoxShadow(
                          color: shadowColor,
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                          spreadRadius: -6,
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: LayoutBuilder(builder: (context, constraints) {
                        final itemWidth =
                            constraints.maxWidth / widget.destinations.length;
                        return Stack(
                          children: [
                            // Sliding active pill.
                            AnimatedBuilder(
                              animation: _indicator,
                              builder: (context, _) {
                                final pos = _indicator.value.clamp(
                                    0.0,
                                    (widget.destinations.length - 1)
                                        .toDouble());
                                return Positioned(
                                  left: pos * itemWidth + 6,
                                  top: 6,
                                  bottom: 6,
                                  width: itemWidth - 12,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: scheme.primary
                                          .withValues(alpha: .14),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: scheme.primary
                                            .withValues(alpha: .28),
                                        width: 1,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                            Row(
                              children: [
                                for (var i = 0;
                                    i < widget.destinations.length;
                                    i++)
                                  _DockItem(
                                    destination: widget.destinations[i],
                                    selected: i == widget.currentIndex,
                                    itemWidth: itemWidth,
                                    reduceMotion: widget.reduceMotion,
                                    onTap: () => _select(i),
                                  ),
                              ],
                            ),
                          ],
                        );
                      }),
                    ),
                  ),
                ),
              ),
            ),
        ),
      ),
    );
  }
}

class _DockItem extends StatefulWidget {
  const _DockItem({
    required this.destination,
    required this.selected,
    required this.itemWidth,
    required this.reduceMotion,
    required this.onTap,
  });

  final BroDockDestination destination;
  final bool selected;
  final double itemWidth;
  final bool reduceMotion;
  final VoidCallback onTap;

  @override
  State<_DockItem> createState() => _DockItemState();
}

class _DockItemState extends State<_DockItem> {
  bool _pressed = false;

  void _setPressed(bool v) {
    if (widget.reduceMotion) return;
    setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final labelColor = widget.selected
        ? scheme.primary
        : scheme.onSurfaceVariant.withValues(alpha: .85);
    final pressScale = _pressed ? .94 : 1.0;

    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.destination.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        onTap: widget.onTap,
        child: SizedBox(
          width: widget.itemWidth,
          height: 62,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 62),
              child: AnimatedScale(
                scale: pressScale,
                duration: Duration(
                    milliseconds: widget.reduceMotion ? 0 : 120),
                curve: Curves.easeOut,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // Icon: animated swap between outlined/filled + tint.
                        AnimatedSwitcher(
                          duration: Duration(
                              milliseconds: widget.reduceMotion ? 0 : 220),
                          switchInCurve: Curves.easeOutBack,
                          switchOutCurve: Curves.easeIn,
                          transitionBuilder: (child, anim) => ScaleTransition(
                            scale: Tween(begin: .7, end: 1.0).animate(anim),
                            child: FadeTransition(opacity: anim, child: child),
                          ),
                          child: KeyedSubtree(
                            key: ValueKey(widget.selected),
                            child: IconTheme(
                              data: IconThemeData(
                                color: labelColor,
                                size: 22,
                              ),
                              child: BroNavIcon(widget.selected
                                  ? widget.destination.selectedIcon
                                  : widget.destination.icon),
                            ),
                          ),
                        ),
                        // Animated unread badge.
                        if (widget.destination.badgeCount > 0)
                          Positioned(
                            right: -7,
                            top: -3,
                            child: _DockBadge(
                              count: widget.destination.badgeCount,
                              reduceMotion: widget.reduceMotion,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    AnimatedDefaultTextStyle(
                      duration: Duration(
                          milliseconds: widget.reduceMotion ? 0 : 180),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: widget.selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: labelColor,
                        letterSpacing: .1,
                        height: 1.1,
                      ),
                      child: Text(
                        widget.destination.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Animated unread-count pill. Scales in when it appears, hides when cleared.
class _DockBadge extends StatelessWidget {
  const _DockBadge({required this.count, required this.reduceMotion});

  final int count;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedSwitcher(
      duration: Duration(milliseconds: reduceMotion ? 0 : 260),
      switchInCurve: Curves.easeOutBack,
      transitionBuilder: (child, anim) => ScaleTransition(
        scale: Tween(begin: .4, end: 1.0).animate(anim),
        child: FadeTransition(opacity: anim, child: child),
      ),
      child: Container(
        key: ValueKey(count),
        padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1.5),
        constraints: const BoxConstraints(minWidth: 16),
        decoration: BoxDecoration(
          color: scheme.primary,
          borderRadius: BorderRadius.circular(9),
          boxShadow: [
            BoxShadow(
              color: scheme.primary.withValues(alpha: .4),
              blurRadius: 6,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Text(
          count > 99 ? '99+' : '$count',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: scheme.onPrimary,
            fontSize: 9,
            fontWeight: FontWeight.w800,
            height: 1.1,
          ),
        ),
      ),
    );
  }
}

