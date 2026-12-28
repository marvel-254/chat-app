import 'package:flutter/material.dart';

import '../../../theme/app_text.dart';
import '../../../theme/bro_visual.dart';
import 'onboarding_chrome.dart';

/// Final setup step, shown after the three tour pages and before auth.
///
/// Multi-select rooms to seed on first sign-in. Option ids match the starter
/// group map in [OnboardingFlags] (`family`, `squad`, `work`, `hangouts`).
final class OnboardingSurveyPage extends StatelessWidget {
  const OnboardingSurveyPage({
    super.key,
    required this.selections,
    required this.onToggle,
    this.onSkip,
    this.busy = false,
  });

  final Set<String> selections;
  final void Function(String id) onToggle;
  final VoidCallback? onSkip;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 22,
              height: 2,
              decoration: BoxDecoration(
                color: theme.colorScheme.primary,
                borderRadius: BorderRadius.circular(1),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              'ONE LAST STEP',
              style: AppText.eyebrow(theme).copyWith(
                color: theme.colorScheme.primary,
                fontSize: 12,
                letterSpacing: 1.2,
              ),
            ),
          ],
        ),
        const SizedBox(height: BroSpacing.md),
        Text(
          'Start with your people.',
          style: BroType.display(theme, compact: true),
        ),
        const SizedBox(height: BroSpacing.sm),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Text(
            'Pick the rooms you want waiting when you sign in. Choose any — or skip and set them up later.',
            style: AppText.body(theme).copyWith(
              fontSize: 16,
              height: 1.5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );

    final options = _buildOptions(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final minHeight =
            (constraints.maxHeight - 24).clamp(0.0, double.infinity);

        final body = wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    flex: 5,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 470),
                        child: copy,
                      ),
                    ),
                  ),
                  const SizedBox(width: 48),
                  Expanded(
                    flex: 5,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: options,
                    ),
                  ),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  copy,
                  const SizedBox(height: 20),
                  options,
                ],
              );

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(wide ? 48 : 24, 8, wide ? 48 : 24, 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1080),
                child: body,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildOptions(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 16.0;
        final maxWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 460.0;
        // Narrow screens need the full tile width for the icon, copy, and
        // selection affordance. Two columns squeeze those controls together.
        final singleColumn = maxWidth < 420;
        final tileWidth = singleColumn ? maxWidth : (maxWidth - gap) / 2;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final option in _options)
                  SizedBox(
                    width: tileWidth,
                    child: SurveyOptionTile(
                      label: option.label,
                      subtitle: option.subtitle,
                      icon: option.icon,
                      selected: selections.contains(option.id),
                      onTap: busy ? () {} : () => onToggle(option.id),
                    ),
                  ),
              ],
            ),
            if (onSkip != null) ...[
              const SizedBox(height: BroSpacing.xs),
              Center(
                child: TextButton(
                  onPressed: busy ? null : onSkip,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    foregroundColor: theme.colorScheme.onSurfaceVariant,
                  ),
                  child: Text(
                    'Skip for now',
                    style: AppText.button(theme).copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _SurveyOption {
  const _SurveyOption({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.icon,
  });

  final String id;
  final String label;
  final String subtitle;
  final IconData icon;
}

const _options = <_SurveyOption>[
  _SurveyOption(
    id: 'family',
    label: 'Family',
    subtitle: 'Blood & history',
    icon: Icons.favorite_outline_rounded,
  ),
  _SurveyOption(
    id: 'squad',
    label: 'Squad',
    subtitle: 'Always in the group',
    icon: Icons.groups_2_outlined,
  ),
  _SurveyOption(
    id: 'work',
    label: 'Work',
    subtitle: 'Calm and focused',
    icon: Icons.work_outline_rounded,
  ),
  _SurveyOption(
    id: 'hangouts',
    label: 'Hangouts',
    subtitle: 'Plans & memories',
    icon: Icons.photo_camera_outlined,
  ),
];
