import 'package:flutter/material.dart';

import '../navigation/app_destinations.dart';
import '../services/appearance_settings.dart';
import '../theme/app_colors.dart' as app_colors;
import '../ui/motion.dart';

/// Screen-specific treatment; no foreground content is blurred or tinted.
enum BroAmbientScreenType { chats, groups, posts, calls, updates, conversation, neutral }

typedef ScreenType = BroAmbientScreenType;

/// Static, theme-aware ambient backdrop. The decorative layer is isolated in a
/// repaint boundary, so streams, scrolling and composers do not repaint it.
class BroAmbientBackground extends StatelessWidget {
  const BroAmbientBackground({
    super.key,
    required this.screenType,
    this.child,
    this.textureEnabled = true,
    this.reducedMotion = false,
    this.performanceMode = false,
    this.animated = false,
  });

  factory BroAmbientBackground.builder(
    BroAmbientScreenType screenType, {
    Key? key,
    Widget? child,
    bool textureEnabled = true,
    bool reducedMotion = false,
    bool performanceMode = false,
    bool animated = false,
  }) => BroAmbientBackground(
    key: key,
    screenType: screenType,
    child: child,
    textureEnabled: textureEnabled,
    reducedMotion: reducedMotion,
    performanceMode: performanceMode,
    animated: animated,
  );

  final BroAmbientScreenType screenType;
  final Widget? child;
  final bool textureEnabled;
  final bool reducedMotion;
  final bool performanceMode;
  final bool animated;

  static BroAmbientScreenType forDestination(int index) => switch (index) {
        AppNav.chats => BroAmbientScreenType.chats,
        AppNav.groups => BroAmbientScreenType.groups,
        AppNav.posts => BroAmbientScreenType.posts,
        AppNav.calls => BroAmbientScreenType.calls,
        AppNav.status => BroAmbientScreenType.updates,
        _ => BroAmbientScreenType.neutral,
      };

  static bool lowPerformanceOf(BuildContext context) =>
      AppearanceSettingsService.current.lowPerformance ||
      (Theme.of(context).extension<BroRenderingTokens>()?.lowPerformance ?? false);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final highContrast = MediaQuery.maybeOf(context)?.highContrast ?? false;
    final low = performanceMode || lowPerformanceOf(context) || highContrast;
    final reduced = reducedMotion || reduceMotionOf(context) ||
        AppearanceSettingsService.current.reduceMotion;
    final backdrop = _AmbientLayers(
      key: ValueKey((screenType, dark, low, textureEnabled)),
      screenType: screenType,
      dark: dark,
      low: low,
      texture: textureEnabled && !low,
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: ExcludeSemantics(
            child: RepaintBoundary(
              child: animated && !reduced && !low
                  ? AnimatedSwitcher(
                      duration: const Duration(milliseconds: MotionTokens.standard),
                      switchInCurve: MotionTokens.entranceEasing,
                      switchOutCurve: MotionTokens.exitEasing,
                      child: backdrop,
                    )
                  : backdrop,
            ),
          ),
        ),
        if (child != null) child!,
      ],
    );
  }
}

class _AmbientLayers extends StatelessWidget {
  const _AmbientLayers({super.key, required this.screenType, required this.dark,
    required this.low, required this.texture});

  final BroAmbientScreenType screenType;
  final bool dark;
  final bool low;
  final bool texture;

  @override
  Widget build(BuildContext context) {
    final base = dark ? app_colors.BroAmbientTokens.baseSurfaceDark
        : app_colors.BroAmbientTokens.baseSurfaceLight;
    if (low) return ColoredBox(color: base);

    final (lime, atmosphere) = switch (screenType) {
      BroAmbientScreenType.chats => (0.075, 0.18),
      BroAmbientScreenType.groups => (0.10, 0.29),
      BroAmbientScreenType.posts => (0.025, 0.08),
      BroAmbientScreenType.calls => (0.065, 0.21),
      BroAmbientScreenType.updates => (0.095, 0.27),
      BroAmbientScreenType.conversation => (0.025, 0.10),
      BroAmbientScreenType.neutral => (0.055, 0.14),
    };
    final cool = dark ? app_colors.BroAmbientTokens.atmosphericCool : const Color(0xFFCBD8E6);
    final charcoal = dark ? app_colors.BroAmbientTokens.atmosphericCharcoal : const Color(0xFFE5EAF1);
    final accent = dark ? app_colors.BroAmbientTokens.ambientLime : const Color(0xFF728A18);
    final purple = dark ? app_colors.BroAmbientTokens.ambientPurple : const Color(0xFFC4B5FD);
    final blue = dark ? app_colors.BroAmbientTokens.ambientBlue : const Color(0xFFBFDBFE);

    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth.isFinite ? constraints.maxWidth : 800.0;
      final glow = (width * 0.68).clamp(280.0, 720.0);
      return ColoredBox(
        color: base,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      cool.withValues(alpha: atmosphere),
                      charcoal.withValues(alpha: atmosphere * 0.33),
                      base.withValues(alpha: 0),
                    ],
                    stops: const [0, 0.42, 1],
                  ),
                ),
              ),
            ),
            Positioned(
              left: -glow * 0.44,
              bottom: -glow * 0.47,
              width: glow,
              height: glow,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: [
                      accent.withValues(alpha: lime),
                      accent.withValues(alpha: lime * 0.27),
                      accent.withValues(alpha: 0),
                    ],
                    stops: const [0, 0.42, 1],
                  ),
                ),
              ),
            ),
            Positioned(
              left: -glow * 0.38,
              top: -glow * 0.42,
              width: glow,
              height: glow,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: [
                      purple.withValues(alpha: dark ? 0.20 : 0.16),
                      purple.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              right: -glow * 0.42,
              bottom: -glow * 0.38,
              width: glow,
              height: glow,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: [
                      blue.withValues(alpha: dark ? 0.18 : 0.14),
                      blue.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            if (screenType == BroAmbientScreenType.groups ||
                screenType == BroAmbientScreenType.updates)
              Positioned(
                right: -glow * 0.55,
                top: -glow * 0.48,
                width: glow,
                height: glow,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      colors: [
                        cool.withValues(alpha: atmosphere * 0.55),
                        cool.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            if (texture)
              Positioned.fill(
                child: IgnorePointer(
                  child: Opacity(
                    opacity: dark ? app_colors.BroAmbientTokens.textureOpacity : 0.055,
                    child: Image.asset(
                      'assets/images/noise_tile.png',
                      repeat: ImageRepeat.repeat,
                      filterQuality: FilterQuality.none,
                      gaplessPlayback: true,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
              ),

          ],
        ),
      );
    });
  }
}

/// Optional rendering override for embedded hosts/tests. The application uses
/// the persisted appearance preference; no separate theme is introduced.
@immutable
class BroRenderingTokens extends ThemeExtension<BroRenderingTokens> {
  const BroRenderingTokens({this.lowPerformance = false});
  final bool lowPerformance;

  @override
  BroRenderingTokens copyWith({bool? lowPerformance}) =>
      BroRenderingTokens(lowPerformance: lowPerformance ?? this.lowPerformance);

  @override
  BroRenderingTokens lerp(BroRenderingTokens? other, double t) =>
      BroRenderingTokens(lowPerformance: t < 0.5 ? lowPerformance : other?.lowPerformance ?? lowPerformance);
}
