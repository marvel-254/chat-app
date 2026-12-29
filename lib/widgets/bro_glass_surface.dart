import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart' as app_colors;
import 'bro_ambient_background.dart';

/// Bounded glass for chrome, cards, overlays, and composer surfaces.
/// The fallback remains readable when blur is unavailable; explicitly disabling
/// blur can instead retain the requested translucent tint for cheap list rows.
class BroGlassSurface extends StatelessWidget {
  const BroGlassSurface({
    super.key,
    this.child,
    this.color,
    this.blurSigma = app_colors.BroAmbientTokens.glassBlur,
    this.borderRadius = app_colors.BroAmbientTokens.glassRadius,
    this.borderWidth = 1,
    this.borderColor,
    this.borderOpacity = 1,
    this.enableShadow = true,
    this.shadowIntensity = app_colors.BroAmbientTokens.shadowIntensity,
    this.opacity = app_colors.BroAmbientTokens.glassOpacity,
    this.fallbackOpacity = app_colors.BroAmbientTokens.glassFallbackOpacity,
    this.useThemeTint = true,
    this.padding = EdgeInsets.zero,
    this.performanceMode = false,
    this.enableBlur = true,
  });

  final Widget? child;
  final Color? color;
  final double blurSigma;
  final double borderRadius;
  final double borderWidth;
  final Color? borderColor;
  final double borderOpacity;
  final bool enableShadow;
  final double shadowIntensity;
  final double opacity;
  final double fallbackOpacity;
  final bool useThemeTint;
  final EdgeInsetsGeometry padding;
  final bool performanceMode;
  final bool enableBlur;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final highContrast = MediaQuery.maybeOf(context)?.highContrast ?? false;
    final low = performanceMode || BroAmbientBackground.lowPerformanceOf(context);
    final desktop = (MediaQuery.maybeOf(context)?.size.width ?? 0) >=
        app_colors.desktopBreakpoint;
    final blur = enableBlur && !low && !highContrast && blurSigma > 0;
    final effectiveBlur = desktop && blur ? blurSigma + 6 : blurSigma;
    final base = color ?? (useThemeTint ? theme.colorScheme.surface : Colors.transparent);
    // Keep the fallback readable without abandoning the glass treatment.
    final readableFallback = fallbackOpacity.clamp(0.90, 1.0).toDouble();
    // Explicitly disabling blur must not accidentally make a surface opaque:
    // list rows use a translucent fill without a per-row BackdropFilter. The
    // readable fallback is still required for low-performance/high-contrast
    // modes or when no blur radius was requested at all.
    final fallbackRequired = low || highContrast || blurSigma <= 0;
    final effectiveOpacity = highContrast
        ? 0.98
        : fallbackRequired
            ? readableFallback
            : opacity.clamp(0.0, 1.0).toDouble();
    final edge = borderColor ?? (dark ? Colors.white : Colors.black);
    final edgeOpacity = borderColor == null
        ? (highContrast ? 0.70 : (dark ? 0.13 : 0.16))
        : (edge.a * borderOpacity).clamp(0.0, 1.0).toDouble();
    final radius = BorderRadius.circular(borderRadius);
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        color: base.withValues(alpha: effectiveOpacity),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(
              alpha: highContrast
                  ? 0.02
                  : desktop
                      ? app_colors.BroAmbientTokens.desktopGlassHighlightOpacity
                      : app_colors.BroAmbientTokens.glassHighlightOpacity,
            ),
            Colors.transparent,
            theme.colorScheme.primary.withValues(
              alpha: highContrast ? 0 : (dark ? 0.025 : 0.018),
            ),
          ],
          stops: const [0, 0.52, 1],
        ),
        borderRadius: radius,
        border: borderWidth > 0
            ? Border.all(color: edge.withValues(alpha: edgeOpacity), width: borderWidth)
            : null,
      ),
      child: Padding(
        padding: padding,
        child: Material(
          type: MaterialType.transparency,
          child: child,
        ),
      ),
    );

    Widget clipped = ClipRRect(
      borderRadius: radius,
      child: blur
          ? BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: effectiveBlur,
                sigmaY: effectiveBlur,
              ),
              child: surface,
            )
          : surface,
    );
    if (enableShadow && shadowIntensity > 0) {
      clipped = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: shadowIntensity * (dark ? 1 : 0.42),
              ),
              blurRadius: desktop ? 30 : 22,
              spreadRadius: -5,
              offset: desktop ? const Offset(0, 12) : const Offset(0, 9),
            ),
            BoxShadow(
              color: edge.withValues(alpha: edgeOpacity * 0.32),
              blurRadius: 1,
              spreadRadius: 0,
              offset: const Offset(0, -1),
            ),
          ],
        ),
        child: clipped,
      );
    }
    return clipped;
  }
}

/// Presets for the shared glass language. Low-performance mode automatically
/// retains the translucent surface and readable fallback without blur.
abstract final class BroGlassStyles {
  static BroGlassSurface navBar({double opacity = 0.78, BorderSide? border, Widget? child}) =>
      BroGlassSurface(
        opacity: opacity,
        borderWidth: border?.width ?? 1,
        borderColor: border?.color,
        enableShadow: false,
        child: child,
      );

  static BroGlassSurface overlay({Widget? child, double opacity = 0.82}) =>
      BroGlassSurface(opacity: opacity, child: child);

  /// Conversation cards keep the tinted glass fill without creating a
  /// BackdropFilter for every row. Chrome and overlays own the bounded blur.
  static BroGlassSurface conversationCard({double opacity = 0.72,
    Color? backgroundColor, Widget? child}) => BroGlassSurface(
      color: backgroundColor, opacity: opacity, borderRadius: 24,
      enableBlur: false, enableShadow: false, child: child);

  /// A floating desktop workspace panel with a softer, deeper glass edge.
  static BroGlassSurface workspace({Widget? child, double opacity = 0.56}) =>
      BroGlassSurface(
        opacity: opacity,
        blurSigma: app_colors.BroAmbientTokens.desktopGlassBlur,
        borderRadius: 24,
        fallbackOpacity: 0.96,
        shadowIntensity:
            app_colors.BroAmbientTokens.desktopGlassShadowIntensity,
        child: child,
      );

  static BroGlassSurface profile({double opacity = 0.78, BorderSide? border, Widget? child}) =>
      BroGlassSurface(
        opacity: opacity,
        borderWidth: border?.width ?? 1,
        borderColor: border?.color,
        child: child,
      );

  static BroGlassSurface messageInput({double opacity = 0.72, Widget? child}) =>
      BroGlassSurface(opacity: opacity, borderRadius: 18,
        enableShadow: false, child: child);
}
