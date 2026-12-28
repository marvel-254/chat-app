import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/motion.dart';
import 'bro_glass_surface.dart';

/// One item in a [ButtonAnchorMenu].
class AnchoredMenuItem<T> {
  const AnchoredMenuItem({
    required this.value,
    required this.label,
    this.icon,
    this.destructive = false,
    this.enabled = true,
  });

  final T value;
  final String label;
  final IconData? icon;
  final bool destructive;
  final bool enabled;
}

/// A compact menu that grows out of the button which opened it.
///
/// Unlike a bottom sheet, this keeps the current desktop context visible. The
/// overlay is positioned from the trigger's render box, clamped to the viewport,
/// and animated from the trigger's direction. It works with both icon buttons
/// and custom trigger children.
class ButtonAnchorMenu<T> extends StatefulWidget {
  const ButtonAnchorMenu({
    super.key,
    required this.items,
    required this.onSelected,
    this.icon = Icons.more_vert,
    this.tooltip = 'More options',
    this.width = 236,
    this.child,
  });

  final List<AnchoredMenuItem<T>> items;
  final ValueChanged<T> onSelected;
  final IconData icon;
  final String tooltip;
  final double width;
  final Widget? child;

  @override
  State<ButtonAnchorMenu<T>> createState() => _ButtonAnchorMenuState<T>();
}

class _ButtonAnchorMenuState<T> extends State<ButtonAnchorMenu<T>>
    with SingleTickerProviderStateMixin {
  final _buttonKey = GlobalKey();
  final _menuHeightPerItem = 48.0;
  OverlayEntry? _entry;
  late final AnimationController _animation;
  late final CurvedAnimation _curved;
  bool _open = false;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      reverseDuration: const Duration(milliseconds: 120),
    );
    _curved = CurvedAnimation(
      parent: _animation,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    );
  }

  @override
  void dispose() {
    _entry?.remove();
    _entry = null;
    _curved.dispose();
    _animation.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_open || _entry != null) {
      _close();
    } else {
      _openMenu();
    }
  }

  void _openMenu() {
    if (!mounted || widget.items.isEmpty) return;
    final button = _buttonKey.currentContext?.findRenderObject();
    final overlay = Overlay.of(context);
    if (button is! RenderBox || !button.attached) return;

    final overlayBox = overlay.context.findRenderObject();
    final overlayOrigin = overlayBox is RenderBox
        ? overlayBox.localToGlobal(Offset.zero)
        : Offset.zero;
    final buttonRect = button.localToGlobal(Offset.zero) & button.size;
    final buttonRelative = buttonRect.shift(-overlayOrigin);
    final viewport = MediaQuery.sizeOf(context);
    final availableWidth = math.max(0.0, viewport.width - 24);
    final width = math.max(1.0, math.min(widget.width, availableWidth));
    final desiredHeight = widget.items.length * _menuHeightPerItem + 12;
    final maxHeight = math.max(56.0, viewport.height - 24);
    final menuHeight = math.min(
      math.max(56.0, desiredHeight),
      maxHeight,
    );

    var left = buttonRelative.right - width;
    var top = buttonRelative.bottom + 8;
    if (top + menuHeight > viewport.height - 12) {
      top = buttonRelative.top - menuHeight - 8;
    }
    final maxLeft = math.max(12.0, viewport.width - width - 12);
    final maxTop = math.max(12.0, viewport.height - menuHeight - 12);
    left = left.clamp(12.0, maxLeft).toDouble();
    top = top.clamp(12.0, maxTop).toDouble();

    final buttonCenter = buttonRelative.center;
    final menuCenter = Offset(left + width / 2, top + menuHeight / 2);
    final alignment = Alignment(
      ((buttonCenter.dx - menuCenter.dx) / (width / 2)).clamp(-1.0, 1.0).toDouble(),
      ((buttonCenter.dy - menuCenter.dy) / (menuHeight / 2)).clamp(-1.0, 1.0).toDouble(),
    );

    setState(() {
      _open = true;
      _closing = false;
    });
    _entry = OverlayEntry(
      builder: (entryContext) => AnimatedBuilder(
        animation: _animation,
        builder: (context, _) {
          final reduced = reduceMotionOf(context);
          final scale = reduced
              ? 1.0
              : Tween<double>(begin: 0.86, end: 1).evaluate(_curved);
          return Stack(
            children: [
              Positioned.fill(
                child: ModalBarrier(
                  dismissible: true,
                  color: Colors.transparent,
                  onDismiss: () => _close(),
                ),
              ),
              Positioned(
                left: left,
                top: top,
                width: width,
                child: Transform.scale(
                  scale: scale,
                  alignment: alignment,
                  child: Opacity(
                    opacity: reduced
                        ? 1.0
                        : _curved.value.clamp(0.0, 1.0).toDouble(),
                    child: _buildMenu(maxHeight: menuHeight),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
    overlay.insert(_entry!);
    if (reduceMotionOf(context)) {
      _animation.value = 1;
    } else {
      _animation.forward(from: 0);
    }
  }

  Widget _buildMenu({required double maxHeight}) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      child: Focus(
        autofocus: true,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape) {
            _close();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Material(
          color: Colors.transparent,
          child: BroGlassSurface(
            color: scheme.surface,
            opacity: 0.94,
            fallbackOpacity: 0.98,
            blurSigma: 24,
            borderRadius: 16,
            shadowIntensity: 0.36,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final item in widget.items)
                      ListTile(
                        dense: true,
                        enabled: item.enabled,
                        leading: item.icon == null
                            ? null
                            : Icon(
                                item.icon!,
                                size: 20,
                                color: item.destructive
                                    ? scheme.error
                                    : scheme.onSurfaceVariant,
                              ),
                        title: Text(
                          item.label,
                          style: TextStyle(
                            color: item.destructive
                                ? scheme.error
                                : scheme.onSurface,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                        ),
                        onTap: item.enabled ? () => _select(item) : null,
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

  Future<void> _select(AnchoredMenuItem<T> item) async {
    if (!item.enabled || _closing) return;
    final value = item.value;
    await _close();
    if (mounted) widget.onSelected(value);
  }

  Future<void> _close() async {
    final entry = _entry;
    if (entry == null || _closing) return;
    _closing = true;
    if (mounted) setState(() => _open = false);
    if (!mounted || reduceMotionOf(context)) {
      entry.remove();
      if (identical(_entry, entry)) _entry = null;
      _closing = false;
      return;
    }
    await _animation.reverse();
    if (!mounted) return;
    entry.remove();
    if (identical(_entry, entry)) _entry = null;
    _closing = false;
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.child;
    if (child != null) {
      return InkWell(
        key: _buttonKey,
        borderRadius: BorderRadius.circular(12),
        onTap: _toggle,
        child: child,
      );
    }
    return IconButton(
      key: _buttonKey,
      tooltip: widget.tooltip,
      icon: AnimatedRotation(
        duration: reduceMotionOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 160),
        turns: _open ? 0.125 : 0,
        child: Icon(widget.icon),
      ),
      onPressed: _toggle,
    );
  }
}
