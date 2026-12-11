import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../navigation/app_destinations.dart';
import '../../theme/app_colors.dart' as app_colors;
import '../../widgets/responsive_app_shell.dart';

class ExploreScreen extends StatelessWidget {
  const ExploreScreen({super.key});

  @override
  Widget build(BuildContext context) => ResponsiveAppShell(
        title: 'Explore',
        navIndex: AppNav.explore,
        showBottomNavigation: true,
        actions: [
          IconButton(
            tooltip: 'Settings',
            onPressed: () => context.push('/settings'),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const SizedBox(height: 8),
                _FeatureCard(
                  icon: Icons.auto_awesome_outlined,
                  selectedIcon: Icons.auto_awesome_rounded,
                  label: 'Bestie',
                  description: 'AI chat assistant. Ask questions, get help, brainstorm ideas.',
                  route: '/bestie',
                  color: app_colors.volt,
                ),
                const SizedBox(height: 16),
                _FeatureCard(
                  icon: Icons.music_note_outlined,
                  selectedIcon: Icons.music_note,
                  label: 'Music',
                  description: 'Discover and play music. Search tracks, create playlists.',
                  route: '/music',
                  color: app_colors.volt,
                ),
                const SizedBox(height: 32),
                Text(
                  'More coming soon',
                  style: TextStyle(
                    color: app_colors.muted,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _ComingSoonChip(
                      icon: Icons.movie_outlined,
                      label: 'Movies',
                    ),
                    _ComingSoonChip(
                      icon: Icons.games_outlined,
                      label: 'Games',
                    ),
                    _ComingSoonChip(
                      icon: Icons.smart_toy_outlined,
                      label: 'Bots',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.description,
    required this.route,
    required this.color,
  });
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final String description;
  final String route;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => context.push(route),
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: _P.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _P.border.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(icon, color: color, size: 32),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        color: _P.text,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: TextStyle(
                        color: _P.muted,
                        fontSize: 14,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: _P.muted, size: 24),
            ],
          ),
        ),
      ),
    );
  }
}

class _ComingSoonChip extends StatelessWidget {
  const _ComingSoonChip({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: _P.surfaceHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _P.border.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: _P.muted, size: 18),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              color: _P.muted,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _P {
  static const surface = app_colors.surface;
  static const surfaceHigh = app_colors.surfaceHigh;
  static const border = app_colors.border;
  static const text = app_colors.text;
  static const muted = app_colors.muted;
}