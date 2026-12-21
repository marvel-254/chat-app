import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../ui/motion.dart';

/// Per-emoji entrance animations. Each widget owns exactly one
/// [AnimationController] and disposes it; [reduceMotionOf] skips the motion.
///
/// The specs (from BRO Posts) per emoji:
///   LOVE: expands, pulses, releases small hearts (see [LoveBurst]).
///   HAHA: bounces with a small rotation.
///   FIRE: flame rises with a flicker.
///   WOW: scales forward and springs back.
///   SAD: gentle tear drop + tiny shake.
///   CLAP: short clap (two quick scales).
///
/// Each effect animates once when triggered (or loops lightly while an anchor
/// is visible); callers stop previously-running effects before starting a new
/// one so repeated taps feel responsive, not cluttered.

/// Scale that springs to `1` with the BRO spring signature. Used as the base
/// "pop in" for any reaction.
class ReactionPop extends StatefulWidget {
  const ReactionPop({
    super.key,
    required this.child,
    this.startScale = 0.3,
    this.stagger = Duration.zero,
  });

  final Widget child;
  final double startScale;
  final Duration stagger;

  @override
  State<ReactionPop> createState() => _ReactionPopState();
}

class _ReactionPopState extends State<ReactionPop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _scale = Tween<double>(begin: widget.startScale, end: 1)
        .animate(_controller);
    if (widget.stagger == Duration.zero) {
      _controller.forward();
    } else {
      Future<void>.delayed(widget.stagger, () {
        if (mounted) _controller.forward();
      });
    }
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        // Keep the final scale so the emoji stays readable after the pop.
        _controller.value = 1.0;
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (reduceMotionOf(context)) return widget.child;
    return ScaleTransition(scale: _scale, child: widget.child);
  }
}

/// LOVE: expands + pulses once, faithful to the "heart expands, pulses and
/// floats" description.
class LoveBurst extends StatefulWidget {
  const LoveBurst({
    super.key,
    required this.color,
    required this.child,
  });

  final Color color;
  final Widget child;

  @override
  State<LoveBurst> createState() => _LoveBurstState();
}

class _LoveBurstState extends State<LoveBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    );
    // 0.6 -> 1.25 -> 1.0 with two pulses.
    _scale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.4, end: 1.25), weight: 35),
      TweenSequenceItem(tween: Tween(begin: 1.25, end: 0.9), weight: 25),
      TweenSequenceItem(tween: Tween(begin: 0.9, end: 1.0), weight: 40),
    ]).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));

    _opacity = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 20),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.0), weight: 60),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 20),
    ]).animate(_controller);
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (reduceMotionOf(context)) return widget.child;
    return ScaleTransition(
      scale: _scale,
      child: FadeTransition(
        opacity: _opacity,
        child: _FloatingHearts(
          color: widget.color,
          controller: _controller,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Small hearts that float upward during the Love burst.
class _FloatingHearts extends StatelessWidget {
  const _FloatingHearts({
    required this.color,
    required this.controller,
    required this.child,
  });

  final Color color;
  final Animation<double> controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) {
        final t = controller.value;
        final lift = t * 26;
        final alpha = (1 - t).clamp(0.0, 1.0);
        return Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            for (final (i, entry) in const [(0, -16.0), (1, 12.0), (2, 2.0)].indexed)
              Positioned(
                top: -8 - lift + (i == 1 ? 6 : 0),
                left: entry.$2 + math.sin(t * 6 + i * 2) * 4,
                child: Opacity(
                  opacity: alpha.clamp(0.0, 1.0),
                  child: Icon(
                    Icons.favorite,
                    size: 10.0 + (i * 2).clamp(0, 6).toDouble(),
                    color: color.withValues(alpha: alpha),
                  ),
                ),
              ),
            child!,
          ],
        );
      },
      child: child,
    );
  }
}

/// HAHA: bounce with a little rotation.
class BounceRotate extends StatefulWidget {
  const BounceRotate({super.key, required this.child});

  final Widget child;

  @override
  State<BounceRotate> createState() => _BounceRotateState();
}

class _BounceRotateState extends State<BounceRotate>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (reduceMotionOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        // Two bounces with alternating rotation.
        final bounce = 1 + 0.28 * math.sin(t * math.pi * 2).abs() * (1 - t * 0.4);
        final rotation = math.sin(t * math.pi * 4) * 0.09;
        return Transform.rotate(
          angle: rotation,
          child: Transform.scale(scale: bounce, child: child),
        );
      },
      child: widget.child,
    );
  }
}

/// FIRE: flame rises with a flicker.
class FlameRise extends StatefulWidget {
  const FlameRise({super.key, required this.child});

  final Widget child;

  @override
  State<FlameRise> createState() => _FlameRiseState();
}

class _FlameRiseState extends State<FlameRise>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 760),
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (reduceMotionOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        final rise = -t * 10;
        final flicker = 1 + 0.12 * math.sin(t * 22);
        return Transform.translate(
          offset: Offset(0, rise),
          child: Transform.scale(scale: flicker, child: child),
        );
      },
      child: widget.child,
    );
  }
}

/// WOW: scales forward and springs back.
class SpringForward extends StatefulWidget {
  const SpringForward({super.key, required this.child});

  final Widget child;

  @override
  State<SpringForward> createState() => _SpringForwardState();
}

class _SpringForwardState extends State<SpringForward>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (reduceMotionOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        final scale = 0.7 + 0.6 * math.sin(math.min(t, 1) * math.pi / 2) *
            (1 - t * 0.45);
        return Transform.scale(scale: scale, child: child);
      },
      child: widget.child,
    );
  }
}

/// SAD: gentle tear + tiny shake.
class TearDrop extends StatefulWidget {
  const TearDrop({super.key, required this.child});

  final Widget child;

  @override
  State<TearDrop> createState() => _TearDropState();
}

class _TearDropState extends State<TearDrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 760),
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (reduceMotionOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        final shake = math.sin(t * math.pi * 2) * 0.04 * (1 - t);
        return Transform.translate(
          offset: Offset(shake * 8, 0),
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

/// CLAP: two quick scale pops.
class ClapPulse extends StatefulWidget {
  const ClapPulse({super.key, required this.child});

  final Widget child;

  @override
  State<ClapPulse> createState() => _ClapPulseState();
}

class _ClapPulseState extends State<ClapPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 540),
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (reduceMotionOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        final pulse = (math.sin(t * math.pi * 3) * 0.22) * (1 - t * 0.5);
        return Transform.scale(scale: 1 + pulse, child: child);
      },
      child: widget.child,
    );
  }
}

/// Chooses the correct effect wrapper for a reaction emoji.
Widget animatedReaction({
  required String emoji,
  required Widget Function() child,
  Color? heartColor,
}) {
  switch (emoji) {
    case '❤️':
      return LoveBurst(
        color: heartColor ?? const Color(0xFFFF4D6D),
        child: child(),
      );
    case '😂':
      return BounceRotate(child: child());
    case '🔥':
      return FlameRise(child: child());
    case '😮':
      return SpringForward(child: child());
    case '😢':
      return TearDrop(child: child());
    case '👏':
      return ClapPulse(child: child());
    default:
      return ReactionPop(child: child());
  }
}
