import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Optional, edge/dock-only destination swipes. The recognizer competes in the
/// normal gesture arena; nested horizontal scrollables and explicit exclusions
/// win. The dock remains the primary, fully accessible navigation mechanism.
class SwipeNavigationCoordinator extends StatefulWidget {
  const SwipeNavigationCoordinator({
    super.key,
    required this.child,
    required this.currentIndex,
    required this.count,
    required this.onDestinationSelected,
    this.enabled = true,
    this.edgeWidth = 24,
  });

  final Widget child;
  final int currentIndex;
  final int count;
  final ValueChanged<int> onDestinationSelected;
  final bool enabled;
  final double edgeWidth;

  @override
  State<SwipeNavigationCoordinator> createState() => _SwipeNavigationCoordinatorState();
}

class _SwipeNavigationCoordinatorState extends State<SwipeNavigationCoordinator> {
  Offset? _down;
  double _distance = 0;
  bool _eligible = false;

  void _start(DragStartDetails details) {
    final down = _down;
    if (down == null || !widget.enabled) return;
    final size = context.size;
    if (size == null) return;
    // The left edge is reserved for Android/iOS back gestures.
    _eligible = down.dx >= widget.edgeWidth &&
        (down.dx >= size.width - widget.edgeWidth || down.dy >= size.height - 82);
    _distance = 0;
  }

  void _end(DragEndDetails details) {
    final eligible = _eligible;
    _eligible = false;
    _down = null;
    if (!eligible || !widget.enabled) return;
    final velocity = details.velocity.pixelsPerSecond.dx;
    if (_distance.abs() < 24 || (_distance.abs() < 55 && velocity.abs() < 420)) return;
    final direction = _distance.abs() > 12 ? _distance : velocity;
    final next = widget.currentIndex + (direction < 0 ? 1 : -1);
    if (next >= 0 && next < widget.count && next != widget.currentIndex) {
      widget.onDestinationSelected(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (event.kind == PointerDeviceKind.touch || event.kind == PointerDeviceKind.mouse) {
          _down = event.localPosition;
        }
      },
      onPointerCancel: (_) {
        _down = null;
        _eligible = false;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: _start,
        onHorizontalDragUpdate: (details) {
          if (_eligible) _distance += details.delta.dx;
        },
        onHorizontalDragEnd: _end,
        child: widget.child,
      ),
    );
  }
}

/// Put this around nested media/controls that must never lose a horizontal
/// gesture to application navigation. Child recognizers still win the arena.
class SwipeNavigationExclusion extends StatelessWidget {
  const SwipeNavigationExclusion({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) {},
        onHorizontalDragUpdate: (_) {},
        onHorizontalDragEnd: (_) {},
        child: child,
      );
}
