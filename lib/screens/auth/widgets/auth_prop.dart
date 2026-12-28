import 'package:flutter/material.dart';

import '../../../ui/hero_motion.dart';
import '../../../ui/motion.dart';

/// Photography used by the auth and onboarding surfaces.
///
/// These are the existing BRO lifestyle photographs, bundled for Android as
/// well as web. No generated prop or decorative 3D scene is needed.
abstract final class AuthArt {
  static const heroPortrait = 'assets/images/bro_hero_portrait.webp';
  static const heroLandscape = 'assets/images/bro_hero_landscape.webp';
  static const heroTogether = 'assets/images/bro_hero_together.webp';
  static const heroCircle = 'assets/images/bro_hero_circle.webp';

  static const heroPortraitAspect = 1200 / 1600;
  static const heroLandscapeAspect = 1200 / 675;
}

/// A photographic hero with a small, pointer-aware drift.
///
/// The previous version animated a cut-out character with a halo and contact
/// shadow. That made the auth screen feel like a rendered advertisement. This
/// version keeps the real photograph still, with only a restrained entrance and
/// pointer response; reduced motion renders a completely still image.
class AuthProp extends StatelessWidget {
  const AuthProp({
    super.key,
    required this.asset,
    required this.height,
    required this.aspectRatio,
    this.animate = true,
    this.floatAmplitude = 5,
    this.yawAmplitude = 0.05,
    this.parallax = 10,
    this.glow = 0.9,
    this.shadow = true,
  });

  final String asset;
  final double height;
  final double aspectRatio;
  final bool animate;
  final double floatAmplitude;
  final double yawAmplitude;
  final double parallax;
  final double glow;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final motion = animate && !reduceMotionOf(context);
    return SizedBox(
      width: double.infinity,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: HeroParallax(
          enabled: motion,
          builder: (context, shift) {
            final dx = shift.dx * parallax * 0.24;
            final dy = shift.dy * parallax * 0.12;
            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: Transform.translate(
                    offset: Offset(dx, dy),
                    child: Image.asset(
                      asset,
                      fit: BoxFit.cover,
                      alignment: aspectRatio < 1
                          ? Alignment.center
                          : Alignment.centerRight,
                      filterQuality: FilterQuality.medium,
                      gaplessPlayback: true,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.08 + 0.04 * glow),
                          Colors.black.withValues(alpha: shadow ? 0.30 : 0.12),
                        ],
                        stops: const [0, 0.62, 1],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
