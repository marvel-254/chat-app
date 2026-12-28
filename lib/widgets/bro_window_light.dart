import 'package:flutter/material.dart';

/// A restrained, static wash of natural light for the BRO surfaces.
///
/// This is intentionally not a looping aurora. It gives the photography and
/// glass a common light source while remaining cheap on Android and respecting
/// high-contrast/reduced-motion rendering preferences.
class BroWindowLight extends StatelessWidget {
  const BroWindowLight({super.key, required this.child, this.intensity = 1});

  final Widget child;
  final double intensity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final highContrast = MediaQuery.maybeOf(context)?.highContrast ?? false;
    final strength = highContrast ? 0.0 : intensity;
    final warm = dark ? const Color(0xFFE7C89A) : const Color(0xFFFFF1D6);
    final cool = dark ? const Color(0xFF27313A) : const Color(0xFFE7EDF0);

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            warm.withValues(alpha: 0.12 * strength),
            cool.withValues(alpha: 0.08 * strength),
            Colors.transparent,
          ],
          stops: const [0, 0.48, 1],
        ),
      ),
      child: child,
    );
  }
}

/// The soft light used above photographic heroes. Kept separate from content so
/// it never intercepts taps or becomes part of the accessibility tree.
class BroLightOverlay extends StatelessWidget {
  const BroLightOverlay({super.key, this.intensity = 1});

  final double intensity;

  @override
  Widget build(BuildContext context) {
    final highContrast = MediaQuery.maybeOf(context)?.highContrast ?? false;
    final strength = highContrast ? 0.0 : intensity;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.65, -0.65),
              radius: 1.1,
              colors: [
                const Color(0xFFFFE8BD).withValues(alpha: 0.20 * strength),
                const Color(0xFFFFE8BD).withValues(alpha: 0.04 * strength),
                Colors.transparent,
              ],
              stops: const [0, 0.48, 1],
            ),
          ),
        ),
      ),
    );
  }
}
