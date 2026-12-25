import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme/app_colors.dart' as app_colors;
import '../ui/motion.dart';

/// Premium ambient background system for BRO.
///
/// A four-layer visual design providing sophisticated ambient lighting
/// without competing with foreground content. Supports dark and light
/// themes, screen-specific configurations, reduced-motion preferences,
/// and performance fallbacks.
///
/// Layer 1 — Base surface: Deep charcoal/navy foundation preserving
/// readability and supporting the BRO visual identity.
///
/// Layer 2 — Ambient lighting: Soft lime illumination around selected
/// screen edges and navigation surfaces. Uses very low alpha overlays
/// to avoid dominating the screen.
///
/// Layer 3 — Atmospheric depth: Subtle slate-blue and cool charcoal
/// tones through controlled gradients and blurred abstract shapes.
///
/// Layer 4 — Texture: Very subtle grain preventing artificially flat
/// feeling. Lightweight, optional, disabled on low-performance mode.
///
/// The intended appearance is premium ambient glassmorphism, not a
/// gaming dashboard. Background supports the glass interface, not
/// competes with it.
class BroAmbientBackground extends StatelessWidget {
  /// Creates an ambient background widget.
  ///
  /// [screenType] determines the visual configuration applied.
  /// [textureEnabled] controls the subtle grain texture layer.
  /// [reducedMotion] disables animated elements if true.
  /// [performanceMode] reduces or disables expensive effects on weak hardware.
  const BroAmbientBackground({
    super.key,
    required this.screenType,
    this.textureEnabled = true,
    this.reducedMotion = false,
    this.performanceMode = false,
  });

  /// Screen-specific ambient configuration.
  ///
  /// Chats: very subtle lime, quiet background.
  /// Groups: slightly more atmospheric depth.
  /// Posts: darker, photography-focused, minimal ambient.
  /// Calls: cinematic dark, subtle lighting for controls.
  /// Updates: slightly more atmospheric, preserves status previews.
  /// Individual conversations: prioritize readability, sparse ambient.
  final BroAmbientScreenType screenType;

  /// Whether texture layer is enabled. Default true; disable on low-end devices.
  final bool textureEnabled;

  /// Whether reduced-motion mode is active.
  final bool reducedMotion;

  /// Performance mode disables expensive blur and animation effects.
  final bool performanceMode;

  /// Returns the base surface color for the current theme and screen type.
  Color _buildBaseSurface(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tokens = app_colors.BroAmbientTokens;

    if (screenType == BroAmbientScreenType.chats) {
      return isDark
          ? app_colors.BroAmbientTokens.baseSurfaceDark
          : app_colors.BroAmbientTokens.baseSurfaceLight;
    }

    // Default: surface from theme with slight tint
    final surface = Theme.of(context).colorScheme.surface;
    return isDark
        ? surface.resolve const Color(0xFF1E1F25) // fallback dark surface
        : surface;
  }

  /// Returns the ambient lighting color for the current screen type.
  Color _buildAmbientLighting(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tokens = app_colors.BroAmbientTokens;

    if (!reducedMotion && !performanceMode) {
      if (screenType == BroAmbientScreenType.calls) {
        // Calls: very subtle, cinematic - almost none
        return Colors.transparent;
      }

      if (screenType == BroAmbientScreenType.posts) {
        // Posts: minimal ambient, focus on media
        return Colors.transparent;
      }

      if (screenType == BroAmbientScreenType.chats) {
        // Chats: very subtle lime accent at bottom
        return isDark
            ? app_colors.BroAmbientTokens.ambientLime.withValues(alpha: 0.03)
            : app_colors.BroAmbientTokens.ambientLime.withValues(alpha: 0.02);
      }

      // Default: groups or updates - subtle lime presence
      return isDark
          ? app_colors.BroAmbientTokens.ambientLime.withValues(alpha: 0.05)
          : app_colors.BroAmbientTokens.ambientLime.withValues(alpha: 0.03);
    }

    // Reduced motion or performance mode: no animated ambient lighting
    return Colors.transparent;
  }

  /// Returns the atmospheric depth gradient for the current screen type.
  Gradient _buildAtmosphericDepth(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tokens = app_colors.BroAmbientTokens;

    if (reducedMotion || performanceMode) {
      // Solid color fallback
      return LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? [
                app_colors.BroAmbientTokens.atmosphericCharcoal,
                app_colors.BroAmbientTokens.baseSurfaceDark,
              ]
            : [
                app_colors.BroAmbientTokens.baseSurfaceLight,
                app_colors.BroAmbientTokens.atmosphericCool,
              ],
      );
    }

    if (screenType == BroAmbientScreenType.posts) {
      // Posts: minimal atmospheric depth behind media areas only
      return LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? [
                Colors.transparent,
                app_colors.BroAmbientTokens.atmosphericCool.withValues(alpha: 0.),
              ]
            : [
                Colors.transparent,
                app_colors.BroAmbientTokens.atmosphericCool.withValues(alpha: 0.),
              ],
      );
    }

    // Default gradient for groups, updates, conversations
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: isDark
          ? [
              tokens.atmosphericCharcoal.withValues(alpha: 0.3),
              tokens.baseSurfaceDark.withValues(alpha: 0.8),
            ]
          : [
              tokens.atmosphericCool.withValues(alpha: 0.1),
              tokens.baseSurfaceLight.withValues(alpha: 0.9),
            ],
    );
  }

  /// Returns the texture painter for subtle grain.
  // ignore: avoid_relative_lib_imports
  Widget _buildTexture(BuildContext context) {
    if (!textureEnabled || reducedMotion || performanceMode) {
      return const SizedBox.shrink();
    }

    return CustomPaint(
      painter: _AmbientTexturePainter(),
      size: Size.infinite,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reducedMotion = SchedulerBinding.instance.platformDispatcher
        .reduceMotion ?? false;
    final effectiveReduceMotion =
        reducedMotion || this.reducedMotion || app_colors.reduceMotionOf(context);

    return Container(
      decoration: BoxDecoration(
        gradient: _buildAtmosphericDepth(context),
        color: _buildBaseSurface(context),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Layer 2: Ambient lighting (static, not animated)
          Positioned(
            bottom: _ambientBottomPosition(context),
            left: _ambientLeftPosition(context),
            child: AnimatedOpacity(
              duration: reducedMotion || performanceMode
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              opacity: _ambientOpacity(context),
              child: Container(
                width: _ambientWidth(context),
                height: _ambientHeight(context),
                decoration: BoxDecoration(
                  color: _buildAmbientLighting(context),
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),
          ),

          // Layer 4: Texture
          _buildTexture(context),
        ],
      ),
    );
  }

  double _ambientBottomPosition(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= app_colors.desktopBreakpoint) return 40;
    if (width >= app_colors.adaptiveBreakpoint) return 30;
    return 20;
  }

  double _ambientLeftPosition(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= app_colors.desktopBreakpoint) return -50;
    if (width >= app_colors.adaptiveBreakpoint) return -30;
    return -20;
  }

  double _ambientWidth(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= app_colors.desktopBreakpoint) return 300;
    if (width >= app_colors.adaptiveBreakpoint) return 200;
    return 120;
  }

  double _ambientHeight(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    if (height >= 1000) return 80;
    if (height >= 600) return 60;
    return 40;
  }

  double _ambientOpacity(BuildContext context) {
    if (reducedMotion || performanceMode) return 0.0;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (screenType == BroAmbientScreenType.chats) {
      return isDark ? 0.3 : 0.2;
    }
    return isDark ? 0.5 : 0.4;
  }
}

/// Screen types for ambient background configuration.
enum BroAmbientScreenType {
  chats,
  groups,
  posts,
  calls,
  updates,
  conversation,
}

/// Creates [BroAmbientBackground] with a [BroAmbientScreenType].
BroAmbientBackground.builder(
  BroAmbientScreenType screenType, {
    bool textureEnabled = true,
    bool reducedMotion = false,
    bool performanceMode = false,
  }) {
  return BroAmbientBackground(
    screenType: screenType,
    textureEnabled: textureEnabled,
    reducedMotion: reducedMotion,
    performanceMode: performanceMode,
  );
}

/// Subtle texture painter for ambient background.
class _AmbientTexturePainter extends CustomPainter {
  @override
  void paint(Canvas canvas) {
    final paint = Paint()
      ..color = Colors.black12
      ..style = PaintingStyle.fill;

    // Very small, subtle noise-like dots
    final random = Random(42);
    for (var i = 0; i < 15; i++) {
      final x = (random.nextDouble() * 1000).ceil().toDouble();
      final y = (random.nextDouble() * 1000).ceil().toDouble();
      canvas.drawCircle(
        Offset(x, y),
        0.5,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AmbientTexturePainter old) => false;
}