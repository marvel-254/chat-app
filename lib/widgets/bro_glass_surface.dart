import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart' as app_colors;
import 'bro_ambient_background.dart';

/// Bounded glass for chrome, cards, overlays, and composer surfaces.
/// The fallback remains readable and opaque enough when blur is unavailable.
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
    final blur = enableBlur && !low && !highContrast && blurSigma > 0;
    final base = color ?? (useThemeTint ? theme.colorScheme.surface : Colors.transparent);
    // Keep the fallback readable without abandoning the glass treatment.
    final readableFallback = fallbackOpacity.clamp(0.90, 1.0);
    final effectiveOpacity = !blur || highContrast
        ? (highContrast ? 0.98 : readableFallback)
        : opacity.clamp(0.0, 1.0);
    final edge = borderColor ?? (dark ? Colors.white : Colors.black);
    final edgeOpacity = borderColor == null
        ? (highContrast ? 0.70 : (dark ? 0.13 : 0.16))
        : (edge.a * borderOpacity).clamp(0.0, 1.0);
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
                  : app_colors.BroAmbientTokens.glassHighlightOpacity,
            ),
            Colors.transparent,
          ],
        ),
        borderRadius: radius,
        border: borderWidth > 0
            ? Border.all(color: edge.withValues(alpha: edgeOpacity), width: borderWidth)
            : null,
      ),
      child: Padding(padding: padding, child: child),
    );

    Widget clipped = ClipRRect(
      borderRadius: radius,
      child: blur
          ? BackdropFilter(
              filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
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
              color: Colors.black.withValues(alpha: shadowIntensity * (dark ? 1 : 0.42)),
              blurRadius: 22,
              spreadRadius: -5,
              offset: const Offset(0, 9),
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

  /// Conversation cards use the same glass treatment as other surfaces.
  static BroGlassSurface conversationCard({double opacity = 0.58,
    Color? backgroundColor, Widget? child}) => BroGlassSurface(
      color: backgroundColor, opacity: opacity, borderRadius: 16,
      enableShadow: false, child: child);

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
