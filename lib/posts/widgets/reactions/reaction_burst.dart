import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../ui/motion.dart';

/// A lightweight floating-emoji burst shown over the media when a reaction is
/// triggered (double-tap Love, or selecting from the tray). The emoji rises,
/// scales, and fades out. One controller drives all particles; it is disposed
/// when the widget is removed.
class ReactionBurst extends StatefulWidget {
  const ReactionBurst({
    super.key,
    required this.controller,
    required this.emoji,
    this.count = 3,
    this.color,
  });

  final Animation<double> controller;
  final String emoji;
  final int count;
  final Color? color;

  @override
  State<ReactionBurst> createState() => _ReactionBurstState();
}

class _ReactionBurstState extends State<ReactionBurst> {
  late final List<_Particle> _particles;

  @override
  void initState() {
    super.initState();
    final rng = math.Random(42);
    _particles = List.generate(widget.count, (i) {
      final angle = -math.pi / 2 + (rng.nextDouble() - 0.5) * 1.1;
      final speed = 40 + rng.nextDouble() * 70;
      return _Particle(
        dx: math.cos(angle) * speed,
        dy: math.sin(angle) * speed,
        rise: 30 + rng.nextDouble() * 40,
        size: 16 + rng.nextDouble() * 14,
        wobble: rng.nextDouble() * 6,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (reduceMotionOf(context)) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, child) {
        final t = widget.controller.value;
        // Fade in fast, fade out slow.
        final opacity = t < 0.2
            ? (t / 0.2).clamp(0.0, 1.0)
            : (1 - (t - 0.2) / 0.8).clamp(0.0, 1.0);
        return IgnorePointer(
          child: Stack(
            alignment: Alignment.center,
            children: [
              for (final p in _particles)
                Positioned(
                  left: p.dx * t + math.sin(t * p.wobble) * 8,
                  top: -p.rise * t - p.dy * t,
                  child: Opacity(
                    opacity: opacity.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: 0.6 + t * 1.2,
                      child: Text(
                        widget.emoji,
                        style: TextStyle(fontSize: p.size, height: 1),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
      child: const SizedBox.shrink(),
    );
  }
}

class _Particle {
  const _Particle({
    required this.dx,
    required this.dy,
    required this.rise,
    required this.size,
    required this.wobble,
  });

  final double dx;
  final double dy;
  final double rise;
  final double size;
  final double wobble;
}
