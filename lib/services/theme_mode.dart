import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Application theme mode (Light / Dark / System).
enum AppThemeMode {
  system('system', 'System'),
  light('light', 'Light'),
  dark('dark', 'Dark');

  const AppThemeMode(this.key, this.label);
  final String key;
  final String label;
}

extension AppThemeModeExt on AppThemeMode {
  ThemeMode get toThemeMode => switch (this) {
        AppThemeMode.system => ThemeMode.system,
        AppThemeMode.light => ThemeMode.light,
        AppThemeMode.dark => ThemeMode.dark,
      };
}

/// Service for managing the user's theme mode preference.
///
/// Persists the choice in SharedPreferences and provides a
/// ValueNotifier for reactive UI updates across the app.
class ThemeModeService {
  ThemeModeService._();
  static const _prefKey = 'app_theme_mode';

  static final ValueNotifier<AppThemeMode> _mode = ValueNotifier(
    AppThemeMode.dark, // default to dark while loading
  );

  static ValueNotifier<AppThemeMode> get mode => _mode;

  /// Initialize from SharedPreferences. Call once during app startup.
  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_prefKey);
    if (stored != null) {
      _mode.value = AppThemeMode.values
          .firstWhere((e) => e.key == stored, orElse: () => AppThemeMode.dark);
    }
  }

  /// Set the theme mode and persist it.
  static Future<void> setMode(AppThemeMode newMode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, newMode.key);
    _mode.value = newMode;
  }

  /// Convenience: get the current mode value synchronously.
  static AppThemeMode get current => _mode.value;
}