import 'package:flutter/material.dart';

/// Presentation state only. GoRouter continues to own destination state.
enum DockVisibility { expanded, collapsed, hidden }

class DockVisibilityController extends ValueNotifier<DockVisibility> {
  DockVisibilityController() : super(DockVisibility.expanded);

  bool _hidden = false;
  double _distance = 0;
  int _direction = 0;

  void setHidden(bool hidden) {
    _hidden = hidden;
    value = hidden ? DockVisibility.hidden : DockVisibility.expanded;
    _distance = 0;
    _direction = 0;
  }

  void expand() {
    if (_hidden) return;
    value = DockVisibility.expanded;
    _distance = 0;
    _direction = 0;
  }

  void collapse() {
    if (_hidden) return;
    value = DockVisibility.collapsed;
    _distance = 0;
    _direction = 0;
  }

  void reset() => expand();

  bool handleScroll(ScrollNotification notification) {
    if (_hidden || notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) return false;
    if (notification is ScrollUpdateNotification) {
      if (notification.metrics.pixels <= 0) {
        expand();
        return false;
      }
      final delta = notification.scrollDelta;
      if (delta == null || delta == 0) return false;
      final direction = delta > 0 ? 1 : -1;
      if (_direction != direction) {
        _direction = direction;
        _distance = 0;
      }
      _distance += delta.abs();
      if (direction > 0 && _distance >= 22 && value != DockVisibility.collapsed) {
        collapse();
      } else if (direction < 0 && _distance >= 12 && value != DockVisibility.expanded) {
        expand();
      }
    }
    return false;
  }
}

/// Ignores horizontal scrollables and nested scroll notifications, so media
/// carousels and lists never accidentally collapse or navigate the shell.
class DockScrollObserver extends StatelessWidget {
  const DockScrollObserver({super.key, required this.controller, required this.child, this.enabled = true});

  final DockVisibilityController controller;
  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollNotification>(
        onNotification: (notification) => enabled ? controller.handleScroll(notification) : false,
        child: child,
      );
}
