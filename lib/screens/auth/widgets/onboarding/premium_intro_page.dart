import 'package:flutter/material.dart';

import '../../../../theme/app_colors.dart' as app_colors;
import '../../../../theme/app_text.dart';
import '../../../../ui/motion.dart';
import '../../../../ui/onboarding_motion.dart';

/// ============================================================================
/// Experience A — THE INTRODUCTION
/// Cinematic opening page with refined BRO wordmark reveal,
/// atmospheric glow, and premium typography.
final class PremiumIntroPage extends StatefulWidget {
  const PremiumIntroPage({super.key});

  @override
  State<PremiumIntroPage> createState() => _PremiumIntroPageState();
}

class _PremiumIntroPageState extends State<PremiumIntroPage>
    with TickerProviderStateMixin {
  late final AnimationController _entranceController;
  late final Animation<double> _contentFade;
  late final Animation<Offset> _contentSlide;
  late final Animation<double> _glowScale;

  @override
  void initState() {
    super.initState();
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );

    _glowScale = Tween<double>(begin: 0.5, end: 1.0).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: const Interval(0, 0.6, curve: Curves.easeOut),
      ),
    );

    _contentFade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: const Interval(0.2, 0.7, curve: Curves.easeOut),
      ),
    );

    _contentSlide = Tween<Offset>(
      begin: const Offset(0, 0.08),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: const Interval(0.2, 0.7, curve: Curves.easeOutQuart),
      ),
    );

    _entranceController.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduce-motion must be read after mount (MediaQuery is inherited and must
    // not be queried in initState). Jump to the end state if the user prefers it.
    if (reduceMotionOf(context)) {
      _entranceController.value = 1.0;
    }
  }

  @override
  void dispose() {
    _entranceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CinematicScene(
      child: Stack(
        children: [
          // Atmospheric glow
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _entranceController,
              builder: (context, _) {
                return Transform.scale(
                  scale: _glowScale.value,
                  child: const AtmosphericGlow(
                    intensity: 0.13,
                  ),
                );
              },
            ),
          ),

          // Content
          SafeArea(
            child: AnimatedBuilder(
              animation: _entranceController,
              builder: (context, _) {
                return FadeTransition(
                  opacity: _contentFade,
                  child: SlideTransition(
                    position: _contentSlide,
                    child: _IntroContent(),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _IntroContent extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        children: [
          const Spacer(flex: 3),
          // Eyebrow
          Semantics(
            header: true,
            child: Text(
              'YOUR PEOPLE. CLOSER.',
              style: AppText.eyebrow(theme).copyWith(
                color: theme.colorScheme.primary,
                letterSpacing: 0.25,
              ),
            ),
          ),
          const SizedBox(height: 16),
          // Wordmark with entrance
          const CinematicWordmark(),
          const SizedBox(height: 32),
          // Headline
          Text(
            'Your people.\nYour space.\nYour BRO.',
            textAlign: TextAlign.center,
            style: AppText.heading.copyWith(
              height: 1.18,
              letterSpacing: -0.5,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 20),
          // Subheadline
          Text(
            'Everything that brings your closest people closer — chat, calls, groups, and moments worth sharing.',
            textAlign: TextAlign.center,
            style: AppText.subheading.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.55,
            ),
          ),
          const Spacer(flex: 4),
          // Decorative 3D mascot placeholder area
          const _MascotArtwork(),
          const Spacer(flex: 3),
        ],
      ),
    );
  }
}

class _MascotArtwork extends StatelessWidget {
  const _MascotArtwork();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SizedBox(
      height: 160,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Glow behind mascot
          Positioned(
            child: Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    app_colors.P.primary.withValues(alpha: 0.2),
                    app_colors.P.primary.withValues(alpha: 0.05),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          // Mascot ring
          Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: app_colors.P.primary.withValues(alpha: 0.4),
                width: 2,
              ),
            ),
            child: Center(
              child: Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      app_colors.P.primary.withValues(alpha: 0.3),
                      theme.colorScheme.primary.withValues(alpha: 0.1),
                    ],
                  ),
                ),
                child: Center(
                  child: Text(
                    'BRO',
                    style: AppText.wordmark(theme).copyWith(
                      fontSize: 24,
                      color: app_colors.P.primary,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Float animation applied via transform
          Positioned(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(seconds: 3),
              curve: Curves.easeInOut,
              builder: (context, value, child) {
                final offset = (value - 0.5).abs() * -12;
                return Transform.translate(
                  offset: Offset(0, offset),
                  child: child,
                );
              },
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: app_colors.P.primary.withValues(alpha: 0.9),
                ),
                child: const Center(
                  child: Text(
                    '✦',
                    style: TextStyle(
                      color: app_colors.P.darkOnAccent,
                      fontSize: 24,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}