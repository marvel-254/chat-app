import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_colors.dart' as app_colors;

/// User-selectable accent colors for the app theme.
enum AccentColor {
  volt('volt', 'Volt', app_colors.volt),
  violet('violet', 'Violet', Color(0xFF7C5CFF)),
  pink('pink', 'Pink', Color(0xFFFF5CA8)),
  cyan('cyan', 'Cyan', Color(0xFF38BDF8)),
  orange('orange', 'Orange', Color(0xFFFF8A3D)),
  green('green', 'Green', Color(0xFF22C55E));

  const AccentColor(this.key, this.label, this.color);
  final String key;
  final String label;
  final Color color;
}

/// Persistent appearance settings beyond the light/dark mode.
class AppearanceSettings {
  const AppearanceSettings({
    this.accent = AccentColor.volt,
    this.cornerRadius = 16.0,
    this.reduceMotion = false,
    this.highContrast = false,
    this.textScale = 1.0,
    this.lowPerformance = false,
  });

  final AccentColor accent;
  final double cornerRadius;
  final bool reduceMotion;

  /// Increases foreground/outline contrast for low-vision users.
  final bool highContrast;

  /// User multiplier layered on top of the system text scale.
  final double textScale;

  /// Disables expensive glass blur and ambient texture without changing layout.
  final bool lowPerformance;

  AppearanceSettings copyWith({
    AccentColor? accent,
    double? cornerRadius,
    bool? reduceMotion,
    bool? highContrast,
    double? textScale,
    bool? lowPerformance,
  }) =>
      AppearanceSettings(
        accent: accent ?? this.accent,
        cornerRadius: cornerRadius ?? this.cornerRadius,
        reduceMotion: reduceMotion ?? this.reduceMotion,
        highContrast: highContrast ?? this.highContrast,
        textScale: textScale ?? this.textScale,
        lowPerformance: lowPerformance ?? this.lowPerformance,
      );

  @override
  bool operator ==(Object other) =>
      other is AppearanceSettings &&
      other.accent == accent &&
      other.cornerRadius == cornerRadius &&
      other.reduceMotion == reduceMotion &&
      other.highContrast == highContrast &&
      other.textScale == textScale &&
      other.lowPerformance == lowPerformance;

  @override
  int get hashCode => Object.hash(
      accent, cornerRadius, reduceMotion, highContrast, textScale, lowPerformance);
}

/// Service for managing and persisting user appearance preferences.
class AppearanceSettingsService {
  AppearanceSettingsService._();

  static const _accentKey = 'appearance_accent';
  static const _radiusKey = 'appearance_corner_radius';
  static const _reduceKey = 'appearance_reduce_motion';
  static const _highContrastKey = 'appearance_high_contrast';
  static const _textScaleKey = 'appearance_text_scale';
  static const _lowPerformanceKey = 'appearance_low_performance';

  static final ValueNotifier<AppearanceSettings> _settings = ValueNotifier(
    const AppearanceSettings(),
  );

  static ValueListenable<AppearanceSettings> get settings => _settings;

  static AppearanceSettings get current => _settings.value;

  /// Initialize from SharedPreferences. Call once during app startup.
  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final accentKey = prefs.getString(_accentKey);
    final radius = prefs.getDouble(_radiusKey);
    final reduce = prefs.getBool(_reduceKey);
    final highContrast = prefs.getBool(_highContrastKey);
    final textScale = prefs.getDouble(_textScaleKey);
    final lowPerformance = prefs.getBool(_lowPerformanceKey);

    final accent = AccentColor.values.firstWhere(
      (e) => e.key == accentKey,
      orElse: () => AccentColor.volt,
    );

    _settings.value = AppearanceSettings(
      accent: accent,
      cornerRadius: _clampRadius(radius ?? 16.0),
      reduceMotion: reduce ?? false,
      highContrast: highContrast ?? false,
      textScale: _clampTextScale(textScale ?? 1.0),
      lowPerformance: lowPerformance ?? false,
    );
  }

  /// Update appearance settings and persist them.
  static double _clampRadius(double value) => value.clamp(8.0, 32.0);

  static double _clampTextScale(double value) => value.clamp(0.85, 1.4);

  static Future<void> set(AppearanceSettings newSettings) async {
    final clamped = newSettings.copyWith(
      cornerRadius: _clampRadius(newSettings.cornerRadius),
      textScale: _clampTextScale(newSettings.textScale),
    );
    _settings.value = clamped;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_accentKey, clamped.accent.key);
    await prefs.setDouble(_radiusKey, clamped.cornerRadius);
    await prefs.setBool(_reduceKey, clamped.reduceMotion);
    await prefs.setBool(_highContrastKey, clamped.highContrast);
    await prefs.setDouble(_textScaleKey, clamped.textScale);
    await prefs.setBool(_lowPerformanceKey, clamped.lowPerformance);
  }
}

/// Applies accent color, corner radius, floating-action-button colors and
/// accessibility preferences to a base theme without rebuilding it from scratch.
ThemeData applyAppearanceTheme(ThemeData base, AppearanceSettings settings) {
  final accent = settings.accent.color;
  final onPrimary =
      accent.computeLuminance() > 0.5 ? Colors.black : Colors.white;
  final radius = BorderRadius.circular(settings.cornerRadius);
  final highContrast = settings.highContrast;
  final isDark = base.brightness == Brightness.dark;
  final highContrastForeground = isDark ? Colors.white : Colors.black;
  final cardSide = highContrast
      ? BorderSide(color: highContrastForeground, width: 1.5)
      : BorderSide.none;
  final cardTheme = base.cardTheme.copyWith(
    shape: RoundedRectangleBorder(borderRadius: radius, side: cardSide),
  );
  final dialogTheme = base.dialogTheme.copyWith(
    shape: RoundedRectangleBorder(borderRadius: radius, side: cardSide),
  );
  final bottomSheetTheme = base.bottomSheetTheme.copyWith(
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(settings.cornerRadius),
      ),
      side: cardSide,
    ),
  );
  final snackBarTheme = base.snackBarTheme.copyWith(
    shape: RoundedRectangleBorder(borderRadius: radius),
  );
  final fabTheme = base.floatingActionButtonTheme.copyWith(
    backgroundColor: accent,
    foregroundColor: onPrimary,
    shape: RoundedRectangleBorder(borderRadius: radius),
  );
  final colorScheme = base.colorScheme.copyWith(
    primary: accent,
    onPrimary: onPrimary,
    onSurface:
        highContrast ? highContrastForeground : base.colorScheme.onSurface,
    onSurfaceVariant: highContrast
        ? highContrastForeground
        : base.colorScheme.onSurfaceVariant,
    outline: highContrast ? highContrastForeground : base.colorScheme.outline,
    outlineVariant:
        highContrast ? highContrastForeground : base.colorScheme.outlineVariant,
  );
  return base.copyWith(
    colorScheme: colorScheme,
    focusColor: accent.withValues(alpha: highContrast ? 0.48 : 0.28),
    highlightColor: accent.withValues(alpha: highContrast ? 0.36 : 0.16),
    splashColor: accent.withValues(alpha: 0.18),
    dividerTheme: base.dividerTheme.copyWith(
      color: highContrast ? highContrastForeground : base.dividerTheme.color,
      thickness: highContrast ? 1.5 : base.dividerTheme.thickness,
    ),
    cardTheme: cardTheme,
    dialogTheme: dialogTheme,
    bottomSheetTheme: bottomSheetTheme,
    snackBarTheme: snackBarTheme,
    floatingActionButtonTheme: fabTheme,
  );
}
