import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_text.dart';
import '../ui/motion.dart';

/// A branded loading composition used by screen-level and startup loaders.
///
/// The visual is deliberately made from the existing BRO artwork and theme
/// colors, so it works in both dark and light appearances. [compact] is used
/// for embedded screen loaders; startup surfaces use the roomier composition.
class PremiumLoader extends StatefulWidget {
  const PremiumLoader({
    super.key,
    required this.label,
    this.compact = false,
    this.showBackdrop = false,
  });

  /// User-safe status copy announced to assistive technology.
  final String label;

  /// Use the smaller card treatment for loaders embedded in a screen.
  final bool compact;

  /// Paint the ambient BRO backdrop behind the loader.
  final bool showBackdrop;

  @override
  State<PremiumLoader> createState() => _PremiumLoaderState();
}

class _PremiumLoaderState extends State<PremiumLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _phase;
  bool? _reduceMotion;

  @override
  void initState() {
    super.initState();
    _phase = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = reduceMotionOf(context);
    if (_reduceMotion == reduce) return;
    _reduceMotion = reduce;
    if (reduce) {
      _phase.stop();
      _phase.value = 0.2;
    } else if (!_phase.isAnimating) {
      _phase.repeat();
    }
  }

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  bool get _reduced => _reduceMotion ?? false;

  @override
  Widget build(BuildContext context) {
    // Landscape and small-window startup screens get the compact composition
    // rather than clipping a tall hero while initialization is in progress.
    final size = MediaQuery.maybeOf(context)?.size;
    final compact = widget.compact ||
        (size?.height ?? 600) < 480 ||
        (size?.width ?? 800) < 360;
    final content = Semantics(
      label: widget.label,
      liveRegion: true,
      excludeSemantics: true,
      child: compact
          ? _buildCompactCard(context)
          : _buildHeroContent(context),
    );

    if (!widget.showBackdrop) return content;

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(child: _buildBackdrop(context)),
        SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
              child: content,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCompactCard(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      constraints: const BoxConstraints(maxWidth: 340),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.34),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildMark(context, size: 58),
          const SizedBox(height: 16),
          Text(
            widget.label,
            textAlign: TextAlign.center,
            style: AppText.subtitle(theme).copyWith(
              color: scheme.onSurfaceVariant,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 18),
          _buildProgress(width: 156),
        ],
      ),
    );
  }

  Widget _buildHeroContent(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'BRO  ·  YOUR PEOPLE, CLOSER',
            textAlign: TextAlign.center,
            style: AppText.eyebrow(theme).copyWith(
              color: scheme.primary,
              fontSize: 10,
              letterSpacing: 1.35,
            ),
          ),
          const SizedBox(height: 26),
          _buildMark(context, size: 92),
          const SizedBox(height: 22),
          Text(
            'BRO',
            style: AppText.wordmark(theme).copyWith(
              fontSize: 25,
              letterSpacing: 6,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Your people, closer.',
            textAlign: TextAlign.center,
            style: AppText.displayLG(theme).copyWith(
              fontSize: 30,
              letterSpacing: -0.9,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'A calmer place for your conversations',
            textAlign: TextAlign.center,
            style: AppText.body(theme).copyWith(
              color: scheme.onSurfaceVariant,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 28),
          _buildProgress(width: 184),
          const SizedBox(height: 16),
          Text(
            widget.label,
            textAlign: TextAlign.center,
            style: AppText.subtitle(theme).copyWith(
              color: scheme.onSurfaceVariant,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMark(BuildContext context, {required double size}) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(size * 0.28);
    return AnimatedBuilder(
      animation: _phase,
      builder: (context, _) {
        final pulse = _reduced
            ? 0.5
            : (math.sin(_phase.value * math.pi * 2) + 1) / 2;
        final scale = _reduced ? 1.0 : 1 + (pulse - 0.5) * 0.035;
        return Transform.scale(
          scale: scale,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: radius,
              border: Border.all(
                color: scheme.primary.withValues(alpha: 0.24 + pulse * 0.12),
              ),
              boxShadow: [
                BoxShadow(
                  color: scheme.primary.withValues(alpha: 0.12 + pulse * 0.10),
                  blurRadius: size * 0.58,
                  spreadRadius: size * 0.035,
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: Image.asset(
                'assets/images/bro_logo.png',
                width: size,
                height: size,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.high,
                gaplessPlayback: true,
                excludeFromSemantics: true,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildProgress({required double width}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : width;
        final progressWidth = math.min(width, available);
        final scheme = Theme.of(context).colorScheme;
        return AnimatedBuilder(
          animation: _phase,
          builder: (context, _) {
            // The bar travels off both edges and is clipped by the track. A
            // fixed phase is used for reduced motion instead of a loop.
            final phase = _reduced
                ? 0.18
                : ((_phase.value * 1.35) % 1.35) - 0.35;
            final radius = BorderRadius.circular(999);
            return SizedBox(
              width: progressWidth,
              height: 3,
              child: ClipRRect(
                borderRadius: radius,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ColoredBox(
                        color: scheme.primary.withValues(alpha: 0.13),
                      ),
                    ),
                    Positioned(
                      left: progressWidth * phase,
                      top: 0,
                      bottom: 0,
                      width: progressWidth * 0.34,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: radius,
                          gradient: LinearGradient(
                            colors: [
                              scheme.primary.withValues(alpha: 0),
                              scheme.primary,
                              scheme.primary.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildBackdrop(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    scheme.surface,
                    dark ? const Color(0xFF0D0E13) : scheme.surface,
                    scheme.surface,
                  ],
                  stops: const [0, 0.52, 1],
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.85, 0.75),
                    radius: 1.15,
                    colors: [
                      scheme.primary.withValues(alpha: dark ? 0.14 : 0.08),
                      scheme.primary.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0.9, -0.65),
                    radius: 1.05,
                    colors: [
                      const Color(0xFF7C3AED).withValues(
                        alpha: dark ? 0.12 : 0.06,
                      ),
                      const Color(0xFF7C3AED).withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
