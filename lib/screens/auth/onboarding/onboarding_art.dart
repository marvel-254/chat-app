import 'package:flutter/material.dart';

import '../../../theme/bro_visual.dart';
import '../../../ui/motion.dart';
import '../../../widgets/bro_glass_surface.dart';
import '../../../widgets/bro_window_light.dart';
import '../widgets/auth_prop.dart';

/// Photography-led scenes for the three onboarding steps.
///
/// Each scene uses one real BRO photograph and one useful glass caption. The
/// entrance is a single short settle; reduced motion renders the final frame.
enum OnboardingArtKind { talk, circle, signal }

class OnboardingArt extends StatelessWidget {
  const OnboardingArt({super.key, required this.kind});

  final OnboardingArtKind kind;

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotionOf(context);
    final asset = switch (kind) {
      OnboardingArtKind.talk => AuthArt.heroLandscape,
      OnboardingArtKind.circle => AuthArt.heroTogether,
      OnboardingArtKind.signal => AuthArt.heroCircle,
    };
    final captionText = switch (kind) {
      OnboardingArtKind.talk => 'Stay close, wherever you are',
      OnboardingArtKind.circle => 'Your circle, your rules',
      OnboardingArtKind.signal => 'Quick to deliver. Quiet by default.',
    };
    final captionIcon = switch (kind) {
      OnboardingArtKind.talk => Icons.chat_bubble_outline_rounded,
      OnboardingArtKind.circle => Icons.groups_2_outlined,
      OnboardingArtKind.signal => Icons.send_rounded,
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        final showCaption = constraints.maxHeight >= 192;
        return ClipRRect(
          borderRadius: BorderRadius.circular(BroSpacing.lg),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: reduce ? 1 : 0.98, end: 1),
            duration: reduce
                ? Duration.zero
                : const Duration(milliseconds: 480),
            curve: Curves.easeOutCubic,
            builder: (context, scale, _) => Transform.scale(
              scale: scale,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fill(
                    child: Image.asset(
                      asset,
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.medium,
                      gaplessPlayback: true,
                      excludeFromSemantics: true,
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
                            Colors.black.withValues(alpha: 0.12),
                            Colors.black.withValues(alpha: 0.58),
                          ],
                          stops: const [0, 0.48, 1],
                        ),
                      ),
                    ),
                  ),
                  const Positioned.fill(child: BroLightOverlay(intensity: 0.5)),
                  if (showCaption)
                    Positioned(
                      left: BroSpacing.sm,
                      right: BroSpacing.sm,
                      bottom: BroSpacing.sm,
                      child: BroGlassSurface(
                        borderRadius: BroSpacing.md,
                        opacity: 0.78,
                        fallbackOpacity: 0.96,
                        enableShadow: false,
                        padding: const EdgeInsets.all(BroSpacing.sm),
                        child: Row(
                          children: [
                            Icon(
                              captionIcon,
                              size: 20,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: BroSpacing.sm),
                            Expanded(
                              child: Text(
                                captionText,
                                style: BroType.caption(Theme.of(context))
                                    .copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurface,
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
