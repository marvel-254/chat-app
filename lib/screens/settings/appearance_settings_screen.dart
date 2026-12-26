import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../services/appearance_settings.dart';
import '../../services/theme_mode.dart';
import '../../widgets/responsive_app_shell.dart';

class AppearanceSettingsScreen extends StatefulWidget {
  const AppearanceSettingsScreen({super.key});

  @override
  State<AppearanceSettingsScreen> createState() =>
      _AppearanceSettingsScreenState();
}

class _AppearanceSettingsScreenState extends State<AppearanceSettingsScreen> {
  AppThemeMode _selectedMode = ThemeModeService.current;
  AccentColor _selectedAccent = AccentColor.volt;
  double _cornerRadius = 16.0;
  bool _reduceMotion = false;
  bool _highContrast = false;
  double _textScale = 1.0;
  bool _lowPerformance = false;

  @override
  void initState() {
    super.initState();
    ThemeModeService.mode.addListener(_onModeChanged);
    AppearanceSettingsService.settings.addListener(_onAppearanceChanged);
    _loadSettings();
  }

  @override
  void dispose() {
    ThemeModeService.mode.removeListener(_onModeChanged);
    AppearanceSettingsService.settings.removeListener(_onAppearanceChanged);
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final settings = AppearanceSettingsService.current;
    if (!mounted) return;
    setState(() {
      _selectedMode = ThemeModeService.current;
      _selectedAccent = settings.accent;
      _cornerRadius = settings.cornerRadius;
      _reduceMotion = settings.reduceMotion;
      _highContrast = settings.highContrast;
      _textScale = settings.textScale;
      _lowPerformance = settings.lowPerformance;
    });
  }

  void _onModeChanged() {
    if (!mounted) return;
    setState(() => _selectedMode = ThemeModeService.current);
  }

  void _onAppearanceChanged() {
    if (!mounted) return;
    final settings = AppearanceSettingsService.current;
    setState(() {
      _selectedAccent = settings.accent;
      _cornerRadius = settings.cornerRadius;
      _reduceMotion = settings.reduceMotion;
      _highContrast = settings.highContrast;
      _textScale = settings.textScale;
      _lowPerformance = settings.lowPerformance;
    });
  }

  void _updateAppearance({
    AccentColor? accent,
    double? cornerRadius,
    bool? reduceMotion,
    bool? highContrast,
    double? textScale,
    bool? lowPerformance,
  }) {
    setState(() {
      _selectedAccent = accent ?? _selectedAccent;
      _cornerRadius = cornerRadius ?? _cornerRadius;
      _reduceMotion = reduceMotion ?? _reduceMotion;
      _highContrast = highContrast ?? _highContrast;
      _textScale = textScale ?? _textScale;
      _lowPerformance = lowPerformance ?? _lowPerformance;
    });
    final previous = AppearanceSettingsService.current;
    AppearanceSettingsService.set(
      previous.copyWith(
        accent: _selectedAccent,
        cornerRadius: _cornerRadius,
        reduceMotion: _reduceMotion,
        highContrast: _highContrast,
        textScale: _textScale,
        lowPerformance: _lowPerformance,
      ),
    ).catchError((_) {});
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
              RadioGroup<AppThemeMode>(
                groupValue: _selectedMode,
                onChanged: (v) async {
                  if (v != null) await ThemeModeService.setMode(v);
                },
                child: Column(
                  children: AppThemeMode.values
                      .map(
                        (mode) => RadioListTile<AppThemeMode>(
                          value: mode,
                          title: Text(mode.label,
                              style: TextStyle(color: cs.onSurface)),
                          subtitle: Text(_subtitleFor(mode),
                              style: TextStyle(color: cs.onSurfaceVariant)),
                          contentPadding: EdgeInsets.zero,
                          activeColor: cs.primary,
                        ),
                      )
                      .toList(),
                ),
              ),
              const SizedBox(height: 24),
              Text('Accent color',
                  style: TextStyle(
                      color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: AccentColor.values.map((color) {
                  final selected = _selectedAccent == color;
                  return ChoiceChip(
                    label: Text(color.label),
                    avatar: CircleAvatar(
                      backgroundColor: color.color,
                      radius: 10,
                      child:
                          selected ? const Icon(Icons.check, size: 12) : null,
                    ),
                    selected: selected,
                    onSelected: (_) => _updateAppearance(accent: color),
                  );
                }).toList(),
              ),
              const SizedBox(height: 24),
              Text('Corner radius',
                  style: TextStyle(
                      color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${_cornerRadius.round()}'),
                subtitle: const Text(
                    'Controls card, dialog, and button corner curves'),
                trailing: Text('${_cornerRadius.round()}.0'),
                onTap: () {},
              ),
              Slider(
                value: _cornerRadius.clamp(8.0, 32.0),
                min: 8,
                max: 32,
                divisions: 12,
                label: '${_cornerRadius.round()}',
                onChanged: (value) => _updateAppearance(cornerRadius: value),
              ),
              const SizedBox(height: 24),
              Text('Motion',
                  style: TextStyle(
                      color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Reduce motion'),
                subtitle: const Text(
                  'Disables looping animations and transitions across the app.',
                ),
                value: _reduceMotion,
                onChanged: (value) => _updateAppearance(reduceMotion: value),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Low-performance mode'),
                subtitle: const Text(
                  'Disables glass blur and ambient texture for smoother rendering.',
                ),
                value: _lowPerformance,
                onChanged: (value) => _updateAppearance(lowPerformance: value),
              ),
              const SizedBox(height: 24),
              Text('Accessibility',
                  style: TextStyle(
                      color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('High contrast'),
                subtitle: const Text(
                  'Strengthens text, outlines and focus indicators.',
                ),
                value: _highContrast,
                onChanged: (value) => _updateAppearance(highContrast: value),
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Text size'),
                subtitle: const Text(
                  'Scales text on top of your system text size.',
                ),
                trailing: Text('${(_textScale * 100).round()}%'),
              ),
              Slider(
                value: _textScale.clamp(0.85, 1.4),
                min: 0.85,
                max: 1.4,
                divisions: 11,
                label: '${(_textScale * 100).round()}%',
                onChanged: (value) => _updateAppearance(textScale: value),
              ),
              const SizedBox(height: 24),
              Text('Note',
                  style: TextStyle(
                      color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text(
                'System mode follows your device setting. Changing any preference applies immediately and persists across restarts.',
                style: TextStyle(
                    fontSize: 13, height: 1.5, color: cs.onSurfaceVariant),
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
