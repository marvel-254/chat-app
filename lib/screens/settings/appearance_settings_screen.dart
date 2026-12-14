import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../theme/app_colors.dart' as app_colors;
import '../../services/core/theme_mode.dart';
import '../../ui/states.dart';
import '../../widgets/responsive_app_shell.dart';

class _P {
  static const bg = app_colors.bg;
  static const surface = app_colors.surface;
  static const surfaceHigh = app_colors.surfaceHigh;
  static const border = app_colors.border;
  static const text = app_colors.text;
  static const muted = app_colors.muted;
  static const primary = app_colors.volt;
  static const darkOnAccent = app_colors.darkOnVolt;
}

class AppearanceSettingsScreen extends StatefulWidget {
  const AppearanceSettingsScreen({super.key});

  @override
  State<AppearanceSettingsScreen> createState() => _AppearanceSettingsScreenState();
}

class _AppearanceSettingsScreenState extends State<AppearanceSettingsScreen> {
  AppThemeMode _selectedMode = ThemeModeService.current;

  @override
  void initState() {
    super.initState();
    ThemeModeService.mode.addListener(_onModeChanged);
  }

  @override
  void dispose() {
    ThemeModeService.mode.removeListener(_onModeChanged);
    super.dispose();
  }

  void _onModeChanged() {
    if (!mounted) return;
    setState(() => _selectedMode = ThemeModeService.current);
  }

  @override
  Widget build(BuildContext context) => ResponsiveAppShell(
        title: 'Appearance',
        navIndex: 0, // Settings is no longer a primary nav destination
        showBottomNavigation: false,
        leading:
            IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text('App theme',
                    style: TextStyle(
                        color: _P.muted, fontWeight: FontWeight.w600)),
                const SizedBox(height: 16),
                ...AppThemeMode.values.map(
                  (mode) => RadioListTile<AppThemeMode>(
                    value: mode,
                    groupValue: _selectedMode,
                    title: Text(mode.label),
                    subtitle: Text(_subtitleFor(mode)),
                    contentPadding: EdgeInsets.zero,
                    activeColor: _P.primary,
                    onChanged: (v) async {
                      if (v != null) await ThemeModeService.setMode(v);
                    },
                  ),
                ),
                const SizedBox(height: 24),
                Text('Note',
                    style: TextStyle(
                        color: _P.muted, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                const Text(
                  'System mode follows your device setting. Changing this preference applies immediately and persists across restarts.',
                  style: TextStyle(fontSize: 13, height: 1.5),
                ),
              ],
            ),
          ),
        ),
      );

  String _subtitleFor(AppThemeMode mode) {
    return switch (mode) {
      AppThemeMode.system => 'Follow device setting',
      AppThemeMode.light => 'Always use light theme',
      AppThemeMode.dark => 'Always use dark theme',
    };
  }
}