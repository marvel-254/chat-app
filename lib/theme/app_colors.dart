import 'package:flutter/material.dart';

import '../widgets/cached_image.dart';

const bg = Color(0xFF121318);
const surface = Color(0xFF1E1F25);
const surfaceHigh = Color(0xFF292A2F);
const surfaceLow = Color(0xFF0D0E13);
const border = Color(0xFF3A3D42);
const text = Color(0xFFE3E1E9);
const muted = Color(0xFF9CA3AF);
const success = Color(0xFF22C55E);
const warning = Color(0xFFFBBF24);
const error = Color(0xFFF87171);
const volt = Color(0xFFD4FF00);
const darkOnVolt = Color(0xFF000000);

const adaptiveBreakpoint = 600.0;
const desktopBreakpoint = 960.0;
const desktopWideBreakpoint = 1200.0;

/// Shared palette compatibility for screens that predate the Material theme.
/// New UI should prefer `Theme.of(context).colorScheme`.
abstract final class P {
  static const bg = Color(0xFF121318);
  static const surface = Color(0xFF1E1F25);
  static const surfaceHigh = Color(0xFF292A2F);
  static const surfaceLow = Color(0xFF0D0E13);
  static const border = Color(0xFF3A3D42);
  static const text = Color(0xFFE3E1E9);
  static const muted = Color(0xFF9CA3AF);
  static const primary = volt;
  static const darkOnAccent = darkOnVolt;
  static const success = Color(0xFF22C55E);
  static const warning = Color(0xFFFBBF24);
  static const error = Color(0xFFF87171);

  static const lightBg = Color(0xFFF5F6F8);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSurfaceHigh = Color(0xFFE9ECF1);
  static const lightBorder = Color(0xFFD6DBE2);
  static const lightText = Color(0xFF151820);
  static const lightMuted = Color(0xFF535D6D);
  static const lightPrimary = Color(0xFF526600);
  static const lightOnVolt = Color(0xFFFFFFFF);
}

enum ScreenSizeClass { compact, tablet, desktop }

ScreenSizeClass screenSizeClassForWidth(double width) {
  if (width < adaptiveBreakpoint) return ScreenSizeClass.compact;
  if (width < desktopBreakpoint) return ScreenSizeClass.tablet;
  return ScreenSizeClass.desktop;
}

/// Appearance settings are applied to Material's card radius in `main.dart`.
double componentRadius(BuildContext context) {
  final shape = Theme.of(context).cardTheme.shape;
  if (shape is RoundedRectangleBorder && shape.borderRadius is BorderRadius) {
    return (shape.borderRadius as BorderRadius).topLeft.x;
  }
  return 16;
}

/// The chat canvas is intentionally separate from ambient chrome. User-selected
/// backgrounds and message contrast take precedence over decorative effects.
BoxDecoration chatCanvas(String name, {String? imageUrl}) {
  if (name == 'custom' && imageUrl != null && imageUrl.isNotEmpty) {
    return BoxDecoration(
      color: bg,
      image: DecorationImage(
        image: cachedImageProvider(imageUrl),
        fit: BoxFit.cover,
        colorFilter: ColorFilter.mode(
          Colors.black.withValues(alpha: 0.48),
          BlendMode.darken,
        ),
      ),
    );
  }
  final colors = chatBackgroundOptions
      .firstWhere((entry) => entry.$1 == name,
          orElse: () => chatBackgroundOptions.first)
      .$3;
  return BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: colors
          .map((color) => color.withValues(alpha: 0.82))
          .toList(),
    ),
  );
}

/// Status-specific palettes are preserved independently of ambient chrome.
abstract final class StatusPalette {
  static const washes = <List<Color>>[
    [Color(0xFF1A1C12), Color(0xFF3D4A00)],
    [Color(0xFF102438), Color(0xFF0D1724)],
    [Color(0xFF241018), Color(0xFF4A1530)],
    [Color(0xFF142A24), Color(0xFF0E1B19)],
  ];

  static const backdrops = <List<Color>>[
    [Color(0xFF1A1C12), Color(0xFF3D4A00)],
    [Color(0xFF102438), Color(0xFF0D1724)],
    [Color(0xFF241018), Color(0xFF4A1530)],
    [Color(0xFF142A24), Color(0xFF0E1B19)],
    [Color(0xFF2A1D35), Color(0xFF191521)],
  ];
}

/// Ambient and glass tokens live alongside the original BRO palette.
abstract final class BroAmbientTokens {
  static const baseSurfaceDark = Color(0xFF14151B);
  static const baseSurfaceLight = Color(0xFFF8F9FA);
  static const ambientLime = Color(0xFFFFF6C3);
  static const ambientLimeDark = Color(0xFFFFF3B0);
  static const accentLime = volt;
  static const atmosphericCool = Color(0xFF2A343F);
  static const atmosphericCharcoal = Color(0xFF1E2127);
  static const subtleGradientStart = Color(0xFF1A1C1B);
  static const subtleGradientEnd = Color(0xFF15161A);
  static const textureOverlay = Color(0xFF000000);

  static const double glassOpacity = 0.68;
  static const double glassFallbackOpacity = 0.94;
  static const double glassBlur = 18;
  static const double glassRadius = 18;
  static const double glassBorderOpacity = 0.14;
  static const double glassHighlightOpacity = 0.07;
  static const double desktopGlassOpacity = 0.56;
  static const double desktopGlassBlur = 28;
  static const double desktopGlassHighlightOpacity = 0.11;
  static const double desktopGlassBorderOpacity = 0.20;
  static const double desktopGlassShadowIntensity = 0.38;
  static const double dockBlur = 18;
  static const double dockRadius = 24;
  static const double dockHeight = 68;
  static const double dockMargin = 14;
  static const double sidebarWidth = 240;
  static const double railWidth = 76;
  static const double hairline = 1;
  static const double shadowIntensity = 0.30;
  static const double textureOpacity = 0.10;
  static const Color ambientPurple = Color(0xFF7C3AED);
  static const Color ambientBlue = Color(0xFF2563EB);
}

const chatBackgroundOptions = <(String, String, List<Color>)>[
  ('default', 'Night', [bg, surfaceLow]),
  ('ocean', 'Ocean', [Color(0xFF102438), Color(0xFF0D1724)]),
  ('forest', 'Forest', [Color(0xFF142A24), Color(0xFF0E1B19)]),
  ('plum', 'Plum', [Color(0xFF2A1D35), Color(0xFF191521)]),
  ('ember', 'Ember', [Color(0xFF34221B), Color(0xFF1D1715)]),
];
