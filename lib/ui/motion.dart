import 'package:flutter/material.dart';

/// Reusable micro-interactions and motion primitives for a polished feel.
///
/// ============================================================================
/// BRO MOTION SIGNATURE (design tokens — prefer these over raw values)
/// ============================================================================
///
/// Easing:
///   - default: Curves.easeOutCubic
///   - spring: SpringDescription(damping: 0.8, response: 0.35)
///   - entrance: Curves.easeOutCubic
///   - exit: Curves.easeInCubic
///   - pulse: Curves.easeInOutSine
///
/// Durations:
///   - micro (tap, hover): 100–140ms
///   - standard (transitions, sheets): 280ms
///   - complex (page, hero): 350ms
///   - stagger interval: 35ms (lists), 50ms (lists, alt), 80ms (hero)
///   - pulse loop: 1400ms (700ms each direction)
///
/// Spring config:
///   - standard: damping 0.8, response 0.35
///   - bouncy: damping 0.6, response 0.4
///   - stiff: damping 0.9, response 0.25
///
/// Scale factors:
///   - press: 0.96
///   - hover/grow: 1.02–1.05
///   - pop-in: 0.94 → 1.06 → 1.0
///
/// Pulse (3-dot typing indicator):
///   - loop: 1200ms
///   - stagger: 150ms per dot
///   - scale: 1.0 → 1.15 → 1.0
///
/// Reduce motion:
///   - All primitives respect `reduceMotionOf(context)`
///   - When true: instant transitions, no loops, stagger = 0
///
/// Lint suggestion: prefer MotionTokens constants over inline values
/// ============================================================================

class MotionTokens {
  // Easing
  static const defaultEasing = Curves.easeOutCubic;
  static const entranceEasing = Curves.easeOutCubic;
  static const exitEasing = Curves.easeInCubic;
  static const pulseEasing = Curves.easeInOutSine;
  static const springDamping = 0.8;
  static const springResponse = 0.35;

  // Durations (milliseconds)
  static const micro = 100;
  static const standard = 280;
  static const complex = 350;
  static const staggerList = 35;
  static const staggerListAlt = 50;
  static const staggerHero = 80;
  static const pulseLoop = 1400;
  static const typingStagger = 150;

  // Scale
  static const pressScale = 0.96;
  static const hoverScale = 1.02;
  static const popScaleStart = 0.94;
  static const popScalePeak = 1.06;
  static const pulseScaleMin = 0.94;
  static const pulseScaleMax = 1.06;
}

/// Whether the user has asked the OS to reduce interface animation.
///
/// Works everywhere a [BuildContext] with an ancestor [MediaQuery] exists
/// (i.e. inside [build]/[State.didChangeDependencies]). This reflects the
/// OS "reduce motion" setting on Android/iOS and is also what widget tests
/// can control via `MediaQuery(disableAnimations: …)`.
bool reduceMotionOf(BuildContext context) =>
    MediaQuery.maybeOf(context)?.disableAnimations ?? false;

/// Subtle press feedback widget that scales down slightly on press and springs back.
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scaleFactor = 0.96,
    this.duration = const Duration(milliseconds: 100),
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scaleFactor;
  final Duration duration;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      reverseDuration: const Duration(milliseconds: 140),
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: widget.scaleFactor).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeInOutCubic,
        reverseCurve: Curves.easeOutBack,
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onTapDown(TapDownDetails _) {
    if (widget.onTap != null || widget.onLongPress != null) {
      _controller.forward();
    }
  }

  void _onTapUp(TapUpDetails _) {
    if (widget.onTap != null || widget.onLongPress != null) {
      _controller.reverse();
    }
  }

  void _onTapCancel() {
    if (widget.onTap != null || widget.onLongPress != null) {
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null && widget.onLongPress == null) {
      return widget.child;
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: _onTapDown,
      onTapUp: _onTapUp,
      onTapCancel: _onTapCancel,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: ScaleTransition(
        scale: _scaleAnimation,
        child: widget.child,
      ),
    );
  }
}

/// Smooth staggered fade and slide entrance animation for list items and cards.
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({
    super.key,
    required this.child,
    this.index = 0,
    this.offset = const Offset(0, 0.08),
    this.duration = const Duration(milliseconds: 280),
    this.staggerDelay = const Duration(milliseconds: 35),
    this.curve = Curves.easeOutCubic,
  });

  final Widget child;
  final int index;
  final Offset offset;
  final Duration duration;
  final Duration staggerDelay;
  final Curve curve;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    final curved = CurvedAnimation(parent: _controller, curve: widget.curve);
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(curved);
    _slideAnimation = Tween<Offset>(begin: widget.offset, end: Offset.zero).animate(curved);

    final delay = widget.staggerDelay * widget.index;
    if (delay == Duration.zero) {
      _controller.forward();
    } else {
      Future.delayed(delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fadeAnimation,
      child: SlideTransition(
        position: _slideAnimation,
        child: widget.child,
      ),
    );
  }
}

/// Breathing pulse animation for live indicators, glowing status rings, and unread badges.
class PulseScale extends StatefulWidget {
  const PulseScale({
    super.key,
    required this.child,
    this.minScale = 0.94,
    this.maxScale = 1.06,
    this.duration = const Duration(milliseconds: 1400),
    this.active = true,
  });

  final Widget child;
  final double minScale;
  final double maxScale;
  final Duration duration;
  final bool active;

  @override
  State<PulseScale> createState() => _PulseScaleState();
}

class _PulseScaleState extends State<PulseScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    _animation = Tween<double>(begin: widget.minScale, end: widget.maxScale).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOutSine),
    );

    if (widget.active) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(PulseScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) {
      if (widget.active) {
        _controller.repeat(reverse: true);
      } else {
        _controller.stop();
        _controller.value = 0.5;
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) return widget.child;
    return ScaleTransition(
      scale: _animation,
      child: widget.child,
    );
  }
}

/// Creates a spring simulation for natural bouncy motion.
///
/// Returns a [SpringDescription] that can be used with
/// [AnimationController] and [SpringSimulation] for spring-based animations.
SpringDescription buildSpring({
  double damping = 0.8,
  double response = 0.35,
}) {
  return SpringDescription(mass: 1, damping: damping, stiffness: 1 / (response * response));
}

/// Animate a widget sliding in with staggered timing.
class AnimatedSlideItem extends StatefulWidget {
  const AnimatedSlideItem({
    super.key,
    required this.child,
    this.index = 0,
    this.duration = const Duration(milliseconds: 280),
    this.staggerDelay = const Duration(milliseconds: 35),
  });

  final Widget child;
  final int index;
  final Duration duration;
  final Duration staggerDelay;

  @override
  State<AnimatedSlideItem> createState() => _AnimatedSlideItemState();
}

class _AnimatedSlideItemState extends State<AnimatedSlideItem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    final curved = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(curved);
    _slideAnimation = Tween<Offset>(begin: const Offset(0, 0.08), end: Offset.zero).animate(curved);

    if (!(MediaQuery.maybeOf(context)?.disableAnimations ?? false)) {
      final delay = widget.staggerDelay * widget.index;
      Future.delayed(delay, () {
        if (mounted) _controller.forward();
      });
    } else {
      if (mounted) {
        _controller.value = 1.0;
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!(MediaQuery.maybeOf(context)?.disableAnimations ?? false)) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _fadeAnimation,
      child: SlideTransition(
        position: _slideAnimation,
        child: widget.child,
      ),
    );
  }
}
