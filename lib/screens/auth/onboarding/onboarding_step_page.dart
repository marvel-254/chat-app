import 'package:flutter/material.dart';

import '../../../theme/app_text.dart';
import '../../../theme/bro_visual.dart';
import 'onboarding_art.dart';

/// One onboarding step: photographic art, an eyebrow with a short accent rule,
/// a display headline and a single supporting sentence.
///
/// Phones keep a compact editorial stack (art above, left-aligned copy below);
/// web/desktop (>= 900 px) splits copy left and art right inside a 1080 px
/// frame. The content scrolls on short screens instead of clipping.
class OnboardingStepPage extends StatelessWidget {
  const OnboardingStepPage({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.art,
  });

  final String eyebrow;
  final String title;
  final String subtitle;
  final OnboardingArtKind art;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;

        if (wide) {
          final artHeight =
              (constraints.maxHeight * 0.58).clamp(220.0, 360.0);
          final minHeight =
              (constraints.maxHeight - 48).clamp(0.0, double.infinity);
          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: minHeight),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1080),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 470),
                            child: _StepCopy(
                              eyebrow: eyebrow,
                              title: title,
                              subtitle: subtitle,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 48),
                      Expanded(
                        flex: 5,
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 420),
                            child: SizedBox(
                              height: artHeight,
                              width: double.infinity,
                              child: OnboardingArt(kind: art),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final artHeight =
            (constraints.maxHeight * 0.36).clamp(170.0, 250.0);
        final minHeight =
            (constraints.maxHeight - 24).clamp(0.0, double.infinity);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: artHeight,
                      width: double.infinity,
                      child: OnboardingArt(kind: art),
                    ),
                    const SizedBox(height: BroSpacing.md),
                    _StepCopy(eyebrow: eyebrow, title: title, subtitle: subtitle),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StepCopy extends StatelessWidget {
  const _StepCopy({
    required this.eyebrow,
    required this.title,
    required this.subtitle,
  });

  final String eyebrow;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final headline =
        BroType.display(theme, compact: !wide);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: BroSpacing.md,
              height: 2,
              decoration: BoxDecoration(
                color: theme.colorScheme.primary,
                borderRadius: BorderRadius.circular(1),
              ),
            ),
            const SizedBox(width: BroSpacing.sm),
            Flexible(
              child: Text(
                eyebrow.toUpperCase(),
                style: AppText.eyebrow(theme).copyWith(
                  color: theme.colorScheme.primary,
                  fontSize: 12,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: BroSpacing.sm),
        Text(title, style: headline),
        const SizedBox(height: BroSpacing.sm),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Text(
            subtitle,
            style: AppText.body(theme).copyWith(
              fontSize: 16,
              height: 1.5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
