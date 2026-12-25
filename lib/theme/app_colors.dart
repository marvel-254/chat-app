import 'package:flutter/material.dart';
import '../widgets/cached_image.dart';

const bg = Color(0xFF121318);
const surface = Color(0xFF1E1F25);
const surfaceHigh = Color(0xFF292A2F);
const surfaceLow = Color(0xFF0D0E13);
// #282: Neutral border - slate neutral instead of olive
const border = Color(0xFF3A3D42);
const text = Color(0xFFE3E1E9);
// #282: Neutral muted - slate-400 instead of yellow-green
const muted = Color(0xFF9CA3AF);
const success = Color(0xFF22C55E);

// Electric Street accents
const volt = Color(0xFFD4FF00); // primary accent (lime)
const darkOnVolt = Color(0xFF000000); // text on lime accents (WCAG AA: 14.9:1)

const adaptiveBreakpoint = 600.0;
const desktopBreakpoint = 960.0;

// #284: Centralized status palette - single source of truth for status gradients
/// Derived from brand colours (volt, slate) not hardcoded hex
class StatusPalette {
  // Wash gradients for status composer - subtle brand-tinted backgrounds
  static const washes = <List<Color>>[
    [Color(0xFF1A1C12), Color(0xFF3D4A00)], // volt-tinted
    [Color(0xFF102438), Color(0xFF0D1724)], // blue-tinted
    [Color(0xFF241018), Color(0xFF4A1530)], // red-tinted
    [Color(0xFF142A24), Color(0xFF0E1B19)], // teal-tinted
  ];

  // Backdrop gradients for status viewer - richer brand-tinted backgrounds
  static const backdrops = <List<Color>>[
    [Color(0xFF1A1C12), Color(0xFF3D4A00)], // volt-tinted
    [Color(0xFF102438), Color(0xFF0D1724)], // blue-tinted
    [Color(0xFF241018), Color(0xFF4A1530)], // red-tinted
    [Color(0xFF142A24), Color(0xFF0E1B19)], // teal-tinted
    [Color(0xFF2A1D35), Color(0xFF191521)], // purple-tinted
  ];
}

/// #285: BRO Ambient Background System — layered visual design tokens.
///
/// These tokens support the BroAmbientBackground widget which provides
/// premium, futuristic ambient lighting across all screens. The system uses
/// four layers: base surface, ambient lighting, atmospheric depth, and texture.
///
/// Important visual restrictions (enforced by the widget):
/// - No excessive neon, large glowing circles, rainbow gradients, busy wallpaper
/// - No constantly moving background animations, heavy photographic backgrounds
/// - Bright backgrounds that reduce text contrast are prohibited
///
/// The intended appearance is sophisticated ambient lighting, not a gaming dashboard.
abstract class BroAmbientTokens {
  // Layer 1: Base surface - deep charcoal/navy foundation
  static const baseSurfaceDark = Color(0xFF14151B);
  static const baseSurfaceLight = Color(0xFFF8F9FA);

  // Layer 2: Ambient lighting - carefully positioned soft lime illumination
  // Used sparingly around selected screen edges, navigation surfaces, and focal points
  static const ambientLime = Color(0xFFFFF6C3); // very pale lime for subtle glow
  static const ambientLimeDark = Color(0xFFFFF3B0);
  static const accentLime = Color(0xFFD4FF00); // primary accent (volt)

  // Layer 3: Atmospheric depth - slate-blue and cool charcoal tones
  // Subtle gradients and blurred abstract shapes creating depth without wallpaper
  static const atmosphericCool = Color(0xFF2A343F); // cool slate-blue
  static const atmosphericCharcoal = Color(0xFF1E2127);
  static const subtleGradientStart = Color(0xFF1A1C1B);
  static const subtleGradientEnd = Color(0xFF15161A);

  // Layer 4: Texture - very subtle grain to prevent flat feeling
  // Lightweight, should not introduce expensive rendering operations
  static const textureOverlay = Color(0xFF000000); // used with very low alpha
}

const chatBackgroundOptions = <(String, String, List<Color>)>[
  ('default', 'Night', [bg, surfaceLow]),
  ('ocean', 'Ocean', [Color(0xFF102438), Color(0xFF0D1724)]),
  ('forest', 'Forest', [Color(0xFF142A24), Color(0xFF0E1B19)]),
  ('plum', 'Plum', [Color(0xFF2A1D35), Color(0xFF191521)]),
  ('ember', 'Ember', [Color(0xFF34221B), Color(0xFF1D1715)]),
];