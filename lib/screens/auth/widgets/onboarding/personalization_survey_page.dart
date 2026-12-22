import 'package:flutter/material.dart';

import '../../../../theme/app_text.dart';
import '../../../../ui/motion.dart';
import '../../../../ui/onboarding_motion.dart';

/// ============================================================================
/// Experience D — PERSONALIZATION SURVEY
/// Enhanced selection interface that respects user preferences:
/// - Category-based organization
/// - Spring feedback on selection
/// - Visual hierarchy showing "why" each option matters
/// - "No thanks" option for privacy-conscious users
final class PersonalizationSurveyPage extends StatefulWidget {
  const PersonalizationSurveyPage({
    super.key,
    required this.selections,
    required this.onToggle,
  });

  final Set<String> selections;
  final void Function(String option) onToggle;

  @override
  State<PersonalizationSurveyPage> createState() => _PersonalizationSurveyPageState();
}

class _PersonalizationSurveyPageState extends State<PersonalizationSurveyPage>
    with TickerProviderStateMixin {
  late final AnimationController _entranceController;
  late final Animation<double> _contentFade;
  late final Animation<Offset> _contentSlide;
  bool _submitted = false;

  @override
  void initState() {
    super.initState();
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );

    _contentFade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: const Interval(0.2, 0.7, curve: Curves.easeOut),
      ),
    );

    _contentSlide = Tween<Offset>(
      begin: const Offset(0, 0.06),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: const Interval(0.2, 0.7, curve: Curves.easeOutQuart),
      ),
    );

    _entranceController.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Read reduce-motion after mount (MediaQuery is inherited; not in initState).
    if (reduceMotionOf(context)) {
      _entranceController.value = 1.0;
    }
  }

  @override
  void dispose() {
    _entranceController.dispose();
    super.dispose();
  }

  void _handleSubmit() {
    if (_submitted) return;
    setState(() => _submitted = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return CinematicScene(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: AtmosphericGlow(topRight: true, intensity: 0.08),
          ),
          Positioned.fill(
            child: SafeArea(
              child: AnimatedBuilder(
                animation: _entranceController,
                builder: (context, _) {
                  return FadeTransition(
                    opacity: _contentFade,
                    child: SlideTransition(
                      position: _contentSlide,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Column(
                          children: [
                            const Spacer(flex: 2),
                            Text(
                              'Make BRO yours.',
                              textAlign: TextAlign.center,
                              style: AppText.heading.copyWith(
                                fontSize: 32,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Help us show you the features you care about most.',
                              textAlign: TextAlign.center,
                              style: AppText.subheading.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const Spacer(flex: 1),
                            Expanded(
                              child: ListView(
                                padding: const EdgeInsets.only(bottom: 16),
                                children: [
                                  _buildCategory(
                                    category: _groupsCategory,
                                    index: 0,
                                    theme: theme,
                                    reduceMotion: reduceMotionOf(context),
                                  ),
                                  _buildCategory(
                                    category: _featuresCategory,
                                    index: 1,
                                    theme: theme,
                                    reduceMotion: reduceMotionOf(context),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(flex: 2),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategory({
    required _CategoryData category,
    required int index,
    required ThemeData theme,
    required bool reduceMotion,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                category.icon,
                size: 18,
                color: theme.colorScheme.primary.withValues(alpha: 0.8),
              ),
              const SizedBox(width: 8),
              Text(
                category.title,
                style: TextStyle(
                  color: theme.colorScheme.onSurface,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...category.options.asMap().entries.map((entry) {
            final option = entry.value;
            final isLast = entry.key == category.options.length - 1;
            return Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 8),
              child: PremiumSelectionChip(
                label: option.label,
                subtitle: option.subtitle,
                icon: option.icon,
                selected: widget.selections.contains(option.id),
                onTap: () {
                  widget.onToggle(option.id);
                  if (!_submitted) _handleSubmit();
                },
                animate: !reduceMotion,
              ),
            );
          }),
          if (index == 1) ...[
            const SizedBox(height: 16),
            Center(
              child: TextButton(
                onPressed: () {
                  widget.onToggle('skip_personalization');
                  if (!_submitted) _handleSubmit();
                },
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                ),
                child: Text(
                  'Skip personalization',
                  style: AppText.button(theme).copyWith(fontWeight: FontWeight.w500),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static final _groupsCategory = _CategoryData(
    id: 'groups',
    title: 'Groups',
    icon: Icons.group_add_rounded,
    options: const [
      _OptionData(
        id: 'family',
        label: 'Family',
        subtitle: 'For gatherings, traditions, and inside jokes.',
        icon: Icons.family_restroom_rounded,
      ),
      _OptionData(
        id: 'friends',
        label: 'Friends',
        subtitle: 'For events, memories, and daily check-ins.',
        icon: Icons.groups_rounded,
      ),
      _OptionData(
        id: 'work',
        label: 'Work',
        subtitle: 'For professional chats and project updates.',
        icon: Icons.work_rounded,
      ),
    ],
  );

  static final _featuresCategory = _CategoryData(
    id: 'features',
    title: 'Features',
    icon: Icons.tune_rounded,
    options: const [
      _OptionData(
        id: 'status',
        label: 'Status updates',
        subtitle: "Let your people know what you're up to.",
        icon: Icons.info_outline,
      ),
      _OptionData(
        id: 'calls',
        label: 'Voice notes',
        subtitle: 'Send a voice message instead of typing.',
        icon: Icons.mic_rounded,
      ),
      _OptionData(
        id: 'moments',
        label: 'Moments',
        subtitle: 'Share photos and memories with your people.',
        icon: Icons.collections_rounded,
      ),
    ],
  );
}

class _CategoryData {
  const _CategoryData({
    required this.id,
    required this.title,
    required this.icon,
    required this.options,
  });

  final String id;
  final IconData icon;
  final String title;
  final List<_OptionData> options;
}

class _OptionData {
  const _OptionData({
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