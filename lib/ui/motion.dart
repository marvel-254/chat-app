import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Reusable micro-interactions and motion primitives for a polished feel.
///
/// ============================================================================
/// BRO MOTION SIGNATURE (design tokens — prefer these over raw values)
/// ============================================================================
///
/// Easing:
///   - default: Curves.easeOutCubic
///   - spring: SpringSimulation(mass: 1, stiffness: 220, damping: 18)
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
/// Spring config (raw physics — no damping-ratio/response abstraction):
///   - mass: 1
///   - stiffness: 220
///   - damping: 18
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
  static const springMass = 1.0;
  static const springStiffness = 220.0;
  static const springDamping = 18.0;
  static const spring = SpringDescription(
    mass: springMass,
    stiffness: springStiffness,
    damping: springDamping,
  );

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
  bool _showFocusHighlight = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      lowerBound: -0.08,
      upperBound: 1.08,
    );
    _scaleAnimation =
        Tween<double>(begin: 1.0, end: widget.scaleFactor).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _animateTo(double target) {
    if (!mounted) return;
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduce) {
      _controller.value = target.clamp(
        _controller.lowerBound,
        _controller.upperBound,
      );
      return;
    }
    _controller.animateWith(
      SpringSimulation(
        buildSpring(),
        _controller.value,
        target,
        _controller.velocity,
      ),
    );
  }

  void _onTapDown(TapDownDetails _) {
    if (widget.onTap != null || widget.onLongPress != null) {
      _animateTo(1.0);
    }
  }

  void _onTapUp(TapUpDetails _) {
    if (widget.onTap != null || widget.onLongPress != null) {
      _animateTo(0.0);
    }
  }

  void _onTapCancel() {
    if (widget.onTap != null || widget.onLongPress != null) {
      _animateTo(0.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null && widget.onLongPress == null) {
      return widget.child;
    }

    final scheme = Theme.of(context).colorScheme;
    final highContrast = MediaQuery.maybeOf(context)?.highContrast ?? false;
    final content = ScaleTransition(
      scale: _scaleAnimation,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: _showFocusHighlight
              ? Border.all(
                  color: scheme.primary,
                  width: highContrast ? 3 : 2,
                )
              : null,
        ),
        child: widget.child,
      ),
    );
    return FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowFocusHighlight: (value) {
        if (!mounted || value == _showFocusHighlight) return;
        setState(() => _showFocusHighlight = value);
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap?.call();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _onTapDown,
        onTapUp: _onTapUp,
        onTapCancel: _onTapCancel,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: content,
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
  Timer? _staggerTimer;
  bool? _reduceMotion;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    final curved = CurvedAnimation(parent: _controller, curve: widget.curve);
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(curved);
    _slideAnimation =
        Tween<Offset>(begin: widget.offset, end: Offset.zero).animate(curved);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = reduceMotionOf(context);
    if (_reduceMotion == reduceMotion) return;
    _reduceMotion = reduceMotion;
    _staggerTimer?.cancel();
    _staggerTimer = null;
    if (reduceMotion) {
      _controller.stop();
      _controller.value = 1.0;
      return;
    }
    _controller.value = 0.0;
    final delay = widget.staggerDelay * widget.index;
    if (delay == Duration.zero) {
      _controller.forward();
    } else {
      _staggerTimer = Timer(delay, () {
        if (mounted && _reduceMotion != true) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _staggerTimer?.cancel();
    _staggerTimer = null;
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (reduceMotionOf(context)) return widget.child;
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
  bool? _reduceMotion;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    _animation =
        Tween<double>(begin: widget.minScale, end: widget.maxScale).animate(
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
      if (widget.active && _reduceMotion != true) {
        _controller.repeat(reverse: true);
      } else {
        _controller.stop();
        _controller.value = 0.5;
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = reduceMotionOf(context);
    if (_reduceMotion == reduceMotion) return;
    _reduceMotion = reduceMotion;
    if (reduceMotion) {
      _controller.stop();
      _controller.value = 0.5;
    } else if (widget.active) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active || reduceMotionOf(context)) return widget.child;
    return ScaleTransition(
      scale: _animation,
      child: widget.child,
    );
  }
}

/// Creates a spring description from raw physical parameters.
///
/// Deliberately avoids the damping-ratio/response abstraction: callers get a
/// real [SpringSimulation] with mass, stiffness, and damping, so motion feels
/// physical instead of being another easing curve.
SpringDescription buildSpring({
  double mass = MotionTokens.springMass,
  double stiffness = MotionTokens.springStiffness,
  double damping = MotionTokens.springDamping,
}) {
  return SpringDescription(mass: mass, stiffness: stiffness, damping: damping);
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

/// Springy overscroll used by feeds and pull-to-refresh lists.
///
/// [BouncingScrollPhysics] supplies the drag boundary behavior; this variant
/// uses a softer, lower-damping spring for a visible elastic settle. The helper
/// below removes the spring entirely when reduced motion is requested.
class ElasticScrollPhysics extends BouncingScrollPhysics {
  const ElasticScrollPhysics({super.parent});

  @override
  ElasticScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return ElasticScrollPhysics(parent: buildParent(ancestor));
  }

  @override
  SpringDescription get spring => const SpringDescription(
        mass: 0.72,
        stiffness: 170,
        damping: 12,
      );
}

/// Returns the appropriate physics for a scrollable surface.
ScrollPhysics elasticScrollPhysics(
  BuildContext context, {
  bool alwaysScrollable = true,
}) {
  if (reduceMotionOf(context)) {
    return alwaysScrollable
        ? const AlwaysScrollableScrollPhysics()
        : const ScrollPhysics();
  }
  return ElasticScrollPhysics(
    parent: alwaysScrollable ? const AlwaysScrollableScrollPhysics() : null,
  );
}

class _AnimatedSlideItemState extends State<AnimatedSlideItem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;
  Timer? _staggerTimer;
  bool? _reduceMotion;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    final curved = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(curved);
    _slideAnimation =
        Tween<Offset>(begin: const Offset(0, 0.08), end: Offset.zero)
            .animate(curved);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = reduceMotionOf(context);
    if (_reduceMotion == reduceMotion) return;
    _reduceMotion = reduceMotion;
    _staggerTimer?.cancel();
    _staggerTimer = null;
    if (reduceMotion) {
      _controller.stop();
      _controller.value = 1.0;
      return;
    }
    _controller.value = 0.0;
    final delay = widget.staggerDelay * widget.index;
    if (delay == Duration.zero) {
      _controller.forward();
    } else {
      _staggerTimer = Timer(delay, () {
        if (mounted && _reduceMotion != true) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _staggerTimer?.cancel();
    _staggerTimer = null;
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (reduceMotionOf(context)) return widget.child;
    return FadeTransition(
      opacity: _fadeAnimation,
      child: SlideTransition(
        position: _slideAnimation,
        child: widget.child,
      ),
    );
  }
}
