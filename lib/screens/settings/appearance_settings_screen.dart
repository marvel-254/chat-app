import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../services/theme_mode.dart';
import '../../widgets/responsive_app_shell.dart';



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
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ResponsiveAppShell(
      title: 'Appearance',
      navIndex: 0,
      showBottomNavigation: false,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () => context.pop(),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text('App theme',
                  style: TextStyle(
                      color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
              const SizedBox(height: 16),
              ...AppThemeMode.values.map(
                (mode) => RadioListTile<AppThemeMode>(
                  value: mode,
                  groupValue: _selectedMode,
                  title: Text(mode.label, style: TextStyle(color: cs.onSurface)),
                  subtitle: Text(_subtitleFor(mode),
                      style: TextStyle(color: cs.onSurfaceVariant)),
                  contentPadding: EdgeInsets.zero,
                  activeColor: cs.primary,
                  onChanged: (v) async {
                    if (v != null) await ThemeModeService.setMode(v);
                  },
                ),
              ),
              const SizedBox(height: 24),
              Text('Note',
                  style: TextStyle(
                      color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text(
                'System mode follows your device setting. Changing this preference applies immediately and persists across restarts.',
                style: TextStyle(fontSize: 13, height: 1.5, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _subtitleFor(AppThemeMode mode) {
    return switch (mode) {
      AppThemeMode.system => 'Follow device setting',
      AppThemeMode.light => 'Always use light theme',
      AppThemeMode.dark => 'Always use dark theme',
    };
  }
}