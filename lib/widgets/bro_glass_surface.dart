import 'package:flutter/material.dart';

import '../theme/app_colors.dart' as app_colors;
import '../ui/motion.dart';

/// Premium glassmorphic surface component for BRO navigation and content areas.
///
/// A reusable glass surface with frosted blur, subtle gradient, and
/// decorative border that embodies the BRO premium visual identity.
/// Designed for use in navigation bars, tab bars, conversation cards,
/// and any area requiring a glass aesthetic.
///
/// The glass effect uses a combination of:
/// - [ blur ]: Frosted glass blur ( Gaussian blur via [backdropFilter] )
/// - [ gradient ]: Subtle gradient for depth without harsh edges
/// - [ border ]: Decorative border with low opacity for definition
/// - [ shadow ]: Minimal elevation shadow for lift
class BroGlassSurface extends StatelessWidget {
  /// Creates a glassmorphic surface.
  ///
  /// [color] is the surface color underneath the glass effect. If null,
  /// the widget uses the theme's surface color with a slight tint.
  /// [blurSigma] controls the blur radius for the frosted effect.
  /// [borderRadius] defines the rounded corners.
  /// [borderWidth] and [borderColor] define the decorative border.
  /// [enableShadow] adds a subtle elevation shadow.
  const BroGlassSurface({
    super.key,
    this.color,
    this.blurSigma = 12.0,
    this.borderRadius = 20.0,
    this.borderWidth = 0.0,
    this.borderColor = Colors.white12,
    this.enableShadow = true,
    this opacity = 0.3,
    this.useThemeTint = true,
  });

  /// Surface color underneath the glass. If null, theme-provided.
  final Color? color;

  /// Blur sigma for frosted glass effect. Higher = more blur, softer.
  final double blurSigma;

  /// Corner radius for the glass surface.
  final double borderRadius;

  /// Decorative border width.
  final double borderWidth;

  /// Decorative border color (low opacity by default).
  final Color borderColor;

  /// Whether to enable the subtle shadow.
  final bool enableShadow;

  /// Overall opacity of the glass surface (0.0 = transparent, 1.0 = opaque).
  final double opacity;

  /// Whether to apply the theme's surface tint.
  final bool useThemeTint;

  /// Returns the glass backdrop filter blur matrix.
  Matrix4 _buildBlurMatrix() {
    // Gaussian approximation using a 3x3 kernel scaled by sigma
    final sigma = blurSigma.clamp(1.0, 50.0);
    // Simple approximation: increase kernel size with sigma
    final kernelSize = sigma.ceil().toInt().clamp(3, 25);
    final offset = kernelSize / 2;
    return Matrix4.diagonal3Values(1, 1, 1)
      ..translate(offset, offset, 0);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = color ?? _resolveSurfaceColor(context);
    final effectiveOpacity = opacity.clamp(0.0, 1.0);

    // Shadow elevation
    final shadowColor = enableShadow
        ? Colors.black.withValues(alpha: isDark ? 0.4 : 0.15)
        : Colors.transparent;

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        color: color, // explicit color prevents flashing
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Frosted glass backdrop
            BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: blurSigma,
                sigmaY: blurSigma,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: surfaceColor.withValues(alpha: effectiveOpacity * 0.1),
                  borderRadius: BorderRadius.circular(borderRadius),
                ),
              ),
            ),

            // Subtle gradient overlay for depth
            Positioned.fill(
              child: AnimatedOpacity(
                duration: app_colors.mediumMotionDuration,
                curve: Curves.easeOutCubic,
                opacity: effectiveOpacity,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: isDark
                          ? [
                              surfaceColor
                                  .withValues(alpha: effectiveOpacity * 0.08),
                              surfaceColor
                                  .withValues(alpha: effectiveOpacity * 0.02),
                            ]
                          : [
                              surfaceColor
                                  .withValues(alpha: effectiveOpacity * 0.04),
                              surfaceColor
                                  .withValues(alpha: effectiveOpacity * 0.01),
                            ],
                      stops: const [0.0, 1.0],
                    ),
                    borderRadius: BorderRadius.circular(borderRadius),
                  ),
                ),
              ),
            ),

            // Decorative border
            if (borderWidth > 0)
              Container(
                decoration: BoxDecoration(
                  border: Border.all(
                    color: borderColor.withValues(alpha: effectiveOpacity),
                    width: borderWidth,
                  ),
                  borderRadius: BorderRadius.circular(borderRadius),
                ),
              ),

            // Minimal shadow elevation
            if (enableShadow)
              Positioned.fill(
                child: Material(
                  color: Colors.transparent,
                  elevation: 2,
                  shadowColor: shadowColor,
                  borderRadius: BorderRadius.circular(borderRadius),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Resolves the surface color based on theme and useThemeTint flag.
  Color _resolveSurfaceColor(BuildContext context) {
    if (useThemeTint) {
      final themeSurface = Theme.of(context).colorScheme.surface;
      final isDark = Theme.of(context).brightness == Brightness.dark;

      if (isDark) {
        // Dark mode: slightly warmer charcoal
        return themeSurface.resolve(const Color(0xFF1E1F25));
      }

      // Light mode: cool surface
      return themeSurface.resolve(const Color(0xFFFAFAFF));
    }

    // Return explicit color if provided without tinting
    return color ?? Colors.transparent;
  }
}

/// Predefined glass surface styles for common BRO use cases.
class BroGlassStyles {
  /// Glass surface for navigation bars and dock areas.
  static BroGlassSurface navBar({
    double opacity = 0.35,
    BorderSide? border,
  }) => BroGlassSurface(
    opacity: opacity,
    borderWidth: border?.width ?? 0.0,
    borderColor: border?.color ?? Colors.white12,
    enableShadow: false,
  );

  /// Glass surface for conversation cards and message bubbles.
  static BroGlassSurface conversationCard({
    double opacity = 0.4,
    Color? backgroundColor,
  }) => BroGlassSurface(
    opacity: opacity,
    color: backgroundColor,
    enableShadow: true,
  );

  /// Glass surface for profile areas and settings.
  static BroGlassSurface profile({
    double opacity = 0.3,
    BorderSide? border,
  }) => BroGlassSurface(
    opacity: opacity,
    borderWidth: border?.width ?? 1.0,
    borderColor: border?.color ?? Colors.white24,
    enableShadow: true,
  );

  /// Glass surface for message input areas.
  static BroGlassSurface messageInput({
    double opacity = 0.45,
  }) => BroGlassSurface(
    opacity: opacity,
    enableShadow: false,
  );
}