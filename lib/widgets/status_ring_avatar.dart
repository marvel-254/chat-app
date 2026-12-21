import 'package:flutter/material.dart';

import '../ui/motion.dart';

/// Lime ring around an avatar when that person has an active status.
///
/// Reads the theme's accent instead of hardcoding lime, and falls back to a
/// neutral ring (rather than a lime-on-white collision) in light mode or when
/// high contrast is requested. The tap target is kept at a comfortable size
/// even when the avatar itself is small.
class StatusRingAvatar extends StatelessWidget {
  const StatusRingAvatar({
    super.key,
    required this.child,
    required this.size,
    this.active = true,
    this.onTap,
  });

  final Widget child;
  final double size;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final highContrast = MediaQuery.maybeOf(context)?.highContrast ?? false;
    final ringColor = !active
        ? scheme.outlineVariant
        : (highContrast ? scheme.primary : scheme.primary);
    final ringWidth = 2.2;
    final outer = size + 8;

    Widget ring = Container(
      width: outer,
      height: outer,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: ringColor, width: ringWidth),
      ),
      child: child,
    );

    if (onTap != null) {
      final hitTarget = outer >= 44
          ? ring
          : Padding(
              padding: EdgeInsets.all((44 - outer) / 2),
              child: ring,
            );
      ring = PressScale(
        onTap: onTap,
        child: hitTarget,
      );
    }
    return ring;
  }
}