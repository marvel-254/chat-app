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

/// Width at which chats/groups switch to nav + list + detail panes.
const desktopWideBreakpoint = 1200.0;

/// Responsive layout tiers for Android/mobile, tablet, and desktop web views.
enum ScreenSizeClass { compact, tablet, desktop }

/// Returns the [ScreenSizeClass] for a given viewport or layout [width].
ScreenSizeClass screenSizeClassForWidth(double width) {
  if (width >= desktopBreakpoint) return ScreenSizeClass.desktop;
  if (width >= adaptiveBreakpoint) return ScreenSizeClass.tablet;
  return ScreenSizeClass.compact;
}

/// #284: Centralized status palette - single source of truth for status gradients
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

const chatBackgroundOptions = <(String, String, List<Color>)>[
  ('default', 'Night', [bg, surfaceLow]),
  ('ocean', 'Ocean', [Color(0xFF102438), Color(0xFF0D1724)]),
  ('forest', 'Forest', [Color(0xFF142A24), Color(0xFF0E1B19)]),
  ('plum', 'Plum', [Color(0xFF2A1D35), Color(0xFF191521)]),
  ('ember', 'Ember', [Color(0xFF34221B), Color(0xFF1D1715)]),
];

class P {
  // Dark theme (default) - existing values
  static const bg = Color(0xFF121318);
  static const surface = Color(0xFF1E1F25);
  static const surfaceHigh = Color(0xFF292A2F);
  static const surfaceLow = Color(0xFF0D0E13);
  static const border = Color(0xFF3A3D42); // #282: neutral slate
  static const text = Color(0xFFE3E1E9);
  static const muted = Color(0xFF9CA3AF); // #282: neutral slate-400
  static const success = Color(0xFF22C55E);
  static const primary = Color(0xFFD4FF00);
  static const volt = Color(0xFFD4FF00);
  static const darkOnAccent = Color(0xFF000000); // WCAG AA: 14.9:1 on volt
  static const error = Color(0xFFFF5252); // standard red for error states

  // #283: Semantic colour tokens
  static const warning = Color(0xFFF59E0B); // amber-500
  static const info = Color(0xFF3B82F6); // blue-500

  // Light theme palette
  static const lightBg = Color(0xFFF8F9FA);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSurfaceHigh = Color(0xFFF1F3F5);
  static const lightSurfaceLow = Color(0xFFE9ECEF);
  static const lightBorder = Color(0xFFDEE2E6);
  static const lightText = Color(0xFF1A1A2E);
  static const lightMuted = Color(0xFF6C757D);
  static const lightSuccess = Color(0xFF198754);
  static const lightPrimary = Color(0xFFD4FF00);
  static const lightVolt = Color(0xFFD4FF00);
  static const lightOnVolt =
      Color(0xFF000000); // pure black on volt for contrast
  static const lightError = Color(0xFFDC3545);
}

/// Resolves BRO's active component corner radius from the current ThemeData.
///
/// `applyAppearanceTheme` writes the user's chosen corner radius into
/// `cardTheme.shape`, so reading it back here keeps every chat surface
/// (search bar, composer, tiles, banners) on the same token instead of each
/// component hand-tuning its own radius. Falls back to 16 when the shape is
/// not a rounded-rectangle border.
double componentRadius(BuildContext context) {
  final shape = Theme.of(context).cardTheme.shape;
  if (shape is RoundedRectangleBorder &&
      shape.borderRadius is BorderRadius) {
    final radius = shape.borderRadius as BorderRadius;
    return radius.topLeft.x;
  }
  return 16;
}

BoxDecoration chatCanvas(String name, {String? imageUrl}) {
  if (imageUrl != null) {
    return BoxDecoration(
        image: DecorationImage(
      image: cachedImageProvider(imageUrl),
      fit: BoxFit.cover,
      colorFilter: ColorFilter.mode(
          Colors.black.withValues(alpha: 0.28), BlendMode.darken),
    ));
  }
  final option = chatBackgroundOptions.firstWhere((entry) => entry.$1 == name,
      orElse: () => chatBackgroundOptions.first);
  return BoxDecoration(
      gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: option.$3));
}
