import 'package:flutter/material.dart';

import '../../../../theme/app_text.dart';
import '../../../../ui/motion.dart';
import '../../../../ui/onboarding_motion.dart';

/// ============================================================================
/// Experience C — FEATURES SHOWCASE
/// Interactive feature cards demonstrating BRO's capabilities:
/// - Voice calls with crystal-clear quality
/// - Private groups with member management
/// - Moments for sharing memories
/// - Status updates that respect boundaries
final class FeaturesShowcasePage extends StatefulWidget {
  const FeaturesShowcasePage({super.key});

  @override
  State<FeaturesShowcasePage> createState() => _FeaturesShowcasePageState();
}

class _FeaturesShowcasePageState extends State<FeaturesShowcasePage>
    with TickerProviderStateMixin {
  late final AnimationController _entranceController;
  late final Animation<double> _contentFade;
  late final Animation<Offset> _contentSlide;
  int _currentFeature = 0;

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

    if (!reduceMotionOf(context)) {
      _entranceController.forward();
    } else {
      _entranceController.value = 1.0;
    }

    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted) _autoProgressFeatures();
    });
  }

  void _autoProgressFeatures() {
    Future.doWhile(() async {
      await Future.delayed(const Duration(seconds: 3));
      if (mounted && _currentFeature < 3) {
        setState(() => _currentFeature++);
        return true;
      }
      return false;
    });
  }

  @override
  void dispose() {
    _entranceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return CinematicScene(
      child: Column(
        children: [
          const AtmosphericGlow(topRight: true, intensity: 0.08),
          Expanded(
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
                              'Everything you need, nothing you don\'t.',
                              textAlign: TextAlign.center,
                              style: AppText.heading.copyWith(
                                fontSize: 32,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Voice, groups, moments, and more — designed for real people.',
                              textAlign: TextAlign.center,
                              style: AppText.subheading.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const Spacer(flex: 2),
                            SizedBox(
                              height: 200,
                              child: PageView.builder(
                                itemCount: 4,
                                onPageChanged: (page) {
                                  setState(() => _currentFeature = page);
                                },
                                itemBuilder: (context, index) {
                                  return _buildFeatureCard(
                                    index: index,
                                    theme: theme,
                                    reduceMotion: reduceMotionOf(context),
                                  );
                                },
                              ),
                            ),
                            const Spacer(flex: 3),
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

  Widget _buildFeatureCard({
    required int index,
    required ThemeData theme,
    required bool reduceMotion,
  }) {
    final feature = _featureData[index];

    return PremiumFeatureCard(
      icon: feature.$1,
      title: feature.$2,
      description: feature.$3,
      animated: !reduceMotion,
    );
  }
}

List<(IconData, String, String)> get _featureData => [
  (Icons.call_rounded, 'Calls', 'Crystal-clear voice calls. No data worries.'),
  (Icons.group_rounded, 'Groups', 'Private spaces for family, squad, work.'),
  (Icons.collections_rounded, 'Moments', 'Share photos and memories with your people.'),
  (Icons.info_outline, 'Status', 'Your status, your rules. Update when you want.'),
];