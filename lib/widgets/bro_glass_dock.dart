import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../navigation/app_destinations.dart';
import '../navigation/dock_visibility_controller.dart';
import '../services/nav_badges.dart';
import '../theme/app_colors.dart' as app_colors;
import '../ui/motion.dart';
import 'bro_glass_surface.dart';
import 'bro_nav_icons.dart';

class BroDockDestination {
  const BroDockDestination({required this.label, required this.icon,
    required this.selectedIcon, required this.route, this.badgeCount = 0});

  final String label;
  final BroNavIconData icon;
  final BroNavIconData selectedIcon;
  final String route;
  final int badgeCount;
}

/// The compact floating dock. It has exactly five primary destinations, a
/// bounded blur, a keyboard-aware hidden state and an icon-only collapsed state.
class BroGlassDock extends StatefulWidget {
  const BroGlassDock({
    super.key,
    required this.destinations,
    required this.currentIndex,
    required this.onDestinationSelected,
    this.reduceMotion = false,
    this.visibility = DockVisibility.expanded,
    this.onExpand,
  });

  final List<BroDockDestination> destinations;
  final int currentIndex;
  final ValueChanged<int> onDestinationSelected;
  final bool reduceMotion;
  final DockVisibility visibility;
  final VoidCallback? onExpand;

  static List<BroDockDestination> defaultDestinations({
    int unreadChats = 0,
    int groupBadge = 0,
    int callBadge = 0,
    int updateBadge = 0,
    int postBadge = 0,
  }) => destinationsFor(NavBadgeData(
    unreadChats: unreadChats,
    pendingGroupInvites: groupBadge,
    missedCalls: callBadge,
  ), updateBadge: updateBadge, postBadge: postBadge);

  static List<BroDockDestination> destinationsFor(NavBadgeData badges,
      {int updateBadge = 0, int postBadge = 0}) => [
    for (final destination in AppNav.destinations)
      BroDockDestination(
        label: destination.label,
        icon: destination.icon,
        selectedIcon: destination.selectedIcon,
        route: destination.route,
        badgeCount: switch (destination.index) {
          AppNav.chats => badges.unreadChats,
          AppNav.groups => badges.pendingGroupInvites,
          AppNav.posts => postBadge,
          AppNav.calls => badges.missedCalls,
          AppNav.status => updateBadge,
          _ => 0,
        },
      ),
  ];

  @override
  State<BroGlassDock> createState() => _BroGlassDockState();
}

class _BroGlassDockState extends State<BroGlassDock> with SingleTickerProviderStateMixin {
  late final AnimationController _indicator;

  @override
  void initState() {
    super.initState();
    _indicator = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      upperBound: 100,
      value: widget.currentIndex.clamp(0, 99).toDouble(),
    );
  }

  @override
  void didUpdateWidget(covariant BroGlassDock old) {
    super.didUpdateWidget(old);
    if (old.currentIndex != widget.currentIndex) {
      final to = widget.currentIndex.clamp(0, 99).toDouble();
      if (widget.reduceMotion || reduceMotionOf(context)) {
        _indicator.value = to;
      } else {
        final from = _indicator.value;
        _indicator.animateWith(SpringSimulation(
          MotionTokens.spring, from, to, (to - from) * 3,
        ));
      }
    }
  }

  @override
  void dispose() {
    _indicator.dispose();
    super.dispose();
  }

  void _select(int index) {
    if (widget.visibility == DockVisibility.collapsed) widget.onExpand?.call();
    if (index == widget.currentIndex) return;
    if (!widget.reduceMotion && !reduceMotionOf(context)) HapticFeedback.selectionClick();
    widget.onDestinationSelected(index);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.destinations.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final reduced = widget.reduceMotion || reduceMotionOf(context);
    final keyboard = media.viewInsets.bottom > 24;
    final hidden = keyboard || widget.visibility == DockVisibility.hidden;
    final collapsed = widget.visibility == DockVisibility.collapsed && !hidden;
    final innerHeight = collapsed ? 52.0 : app_colors.BroAmbientTokens.dockHeight;
    final height = hidden ? 0.0 : innerHeight;

    return SafeArea(
      top: false,
      bottom: !hidden,
      child: AnimatedSlide(
        duration: reduced ? Duration.zero : const Duration(milliseconds: 220),
        curve: MotionTokens.entranceEasing,
        offset: hidden ? const Offset(0, 1.1) : Offset.zero,
        child: AnimatedOpacity(
          duration: reduced ? Duration.zero : const Duration(milliseconds: 180),
          opacity: hidden ? 0 : 1,
          child: IgnorePointer(
            ignoring: hidden,
            child: ExcludeFocus(
              excluding: hidden,
              child: ExcludeSemantics(
                excluding: hidden,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  heightFactor: 1,
                  child: AnimatedContainer(
                    duration: reduced ? Duration.zero : const Duration(milliseconds: 200),
                    curve: MotionTokens.defaultEasing,
                    height: height,
                    child: ClipRect(child: OverflowBox(
                      alignment: Alignment.topCenter,
                      minHeight: innerHeight,
                      maxHeight: innerHeight,
                      child: BroGlassSurface(
                      color: dark ? const Color(0xFF141821) : Colors.white,
                      opacity: 0.72,
                      blurSigma: app_colors.BroAmbientTokens.dockBlur,
                      borderRadius: app_colors.BroAmbientTokens.dockRadius,
                      child: LayoutBuilder(builder: (context, constraints) {
                        final itemWidth = constraints.maxWidth / widget.destinations.length;
                        return Stack(
                          children: [
                            AnimatedBuilder(
                              animation: _indicator,
                              builder: (context, _) {
                                final position = _indicator.value.clamp(0.0, (widget.destinations.length - 1).toDouble());
                                return Positioned(
                                  left: position * itemWidth + 6,
                                  top: 6,
                                  bottom: 6,
                                  width: (itemWidth - 12).clamp(0.0, double.infinity),
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: scheme.primary.withValues(alpha: dark ? 0.90 : 0.88),
                                      borderRadius: BorderRadius.circular(21),
                                      border: Border.all(color: scheme.primary.withValues(alpha: 0.42)),
                                    ),
                                  ),
                                );
                              },
                            ),
                            Row(
                              children: [
                                for (var i = 0; i < widget.destinations.length; i++)
                                  _DockItem(
                                    destination: widget.destinations[i],
                                    selected: i == widget.currentIndex,
                                    itemWidth: itemWidth,
                                    collapsed: collapsed,
                                    reduceMotion: reduced,
                                    onTap: () => _select(i),
                                  ),
                              ],
                            ),
                          ],
                        );
                      }),
                    ),
                    )),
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
  const _DockItem({required this.destination, required this.selected,
    required this.itemWidth, required this.collapsed, required this.reduceMotion,
    required this.onTap});

  final BroDockDestination destination;
  final bool selected;
  final double itemWidth;
  final bool collapsed;
  final bool reduceMotion;
  final VoidCallback onTap;

  @override
  State<_DockItem> createState() => _DockItemState();
}

class _DockItemState extends State<_DockItem> {
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = widget.selected ? scheme.onPrimary : scheme.onSurfaceVariant;
    final badge = widget.destination.badgeCount;
    return Semantics(
      button: true,
      enabled: true,
      focusable: true,
      selected: widget.selected,
      label: badge > 0 ? '${widget.destination.label}, $badge unread' : widget.destination.label,
      onTap: widget.onTap,
      child: ExcludeSemantics(
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowFocusHighlight: (focused) => setState(() => _focused = focused),
          actions: <Type, Action<Intent>>{
            ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
              widget.onTap();
              return null;
            }),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) { if (!widget.reduceMotion) setState(() => _pressed = true); },
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: widget.onTap,
            child: Tooltip(
              message: widget.destination.label,
              child: SizedBox(
                width: widget.itemWidth,
                height: widget.collapsed ? 52 : app_colors.BroAmbientTokens.dockHeight,
                child: AnimatedScale(
                  scale: _pressed ? 0.95 : 1,
                  duration: widget.reduceMotion ? Duration.zero : const Duration(milliseconds: MotionTokens.micro),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(21),
                      border: _focused ? Border.all(color: scheme.primary, width: 2) : null,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            AnimatedSwitcher(
                              duration: widget.reduceMotion ? Duration.zero : const Duration(milliseconds: 180),
                              switchInCurve: MotionTokens.entranceEasing,
                              child: KeyedSubtree(
                                key: ValueKey(widget.selected),
                                child: BroNavIcon(widget.selected ? widget.destination.selectedIcon : widget.destination.icon,
                                  size: 23, color: color),
                              ),
                            ),
                            if (badge > 0)
                              Positioned(right: -8, top: -4,
                                child: _DockBadge(count: badge, reduceMotion: widget.reduceMotion)),
                          ],
                        ),
                        if (!widget.collapsed) ...[
                          const SizedBox(height: 3),
                          Text(widget.destination.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10, height: 1.1,
                              color: color, fontWeight: widget.selected ? FontWeight.w700 : FontWeight.w500)),
                        ],
                      ],
                    ),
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

class _DockBadge extends StatelessWidget {
  const _DockBadge({required this.count, required this.reduceMotion});
  final int count;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedSwitcher(
      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 180),
      child: Container(
        key: ValueKey(count),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        constraints: const BoxConstraints(minWidth: 16),
        decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(8)),
        child: Text(count > 99 ? '99+' : '$count', textAlign: TextAlign.center,
          style: TextStyle(color: scheme.onPrimary, fontSize: 9,
            fontWeight: FontWeight.w800, height: 1.1)),
      ),
    );
  }
}
