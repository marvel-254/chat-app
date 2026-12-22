import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../theme/app_text.dart';
import '../../ui/motion.dart';
import '../../ui/auth_backdrop.dart';
import '../../ui/onboarding_motion.dart';
import '../../services/onboarding_flags.dart';
import '../../theme/app_colors.dart' as app_colors;
import 'widgets/onboarding/premium_intro_page.dart';
import 'widgets/onboarding/conversations_demo_page.dart';
import 'widgets/onboarding/features_showcase_page.dart';
import 'widgets/onboarding/personalization_survey_page.dart';
import 'widgets/onboarding/auth_entrance_page.dart';

const _onboardingSeenKey = 'bro_onboarding_seen';
bool onboardingCompleted = false;

Future<void> loadOnboardingStatus() async {
  final preferences = await SharedPreferences.getInstance();
  onboardingCompleted = preferences.getBool(_onboardingSeenKey) ?? false;
}

Future<void> markOnboardingComplete() async {
  final preferences = await SharedPreferences.getInstance();
  await preferences.setBool(_onboardingSeenKey, true);
  onboardingCompleted = true;
  await OnboardingFlags.markCoreComplete();
}

void goToSignIn(BuildContext context) => context.go('/login');

void goToSignUp(BuildContext context) => context.go('/login');

/// Premium multi-page onboarding with cinematic transitions and polished motions.
/// 
/// Four experiences:
/// 1. Premium Intro — Cinematic opening with wordmark reveal
/// 2. Conversations Demo — Animated message demonstration
/// 3. Features Showcase — Feature cards with micro-interactions
/// 4. Personalization Survey — Enhanced selection with spring feedback
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  static const int _pageCount = 4;
  bool _continuing = false;
  String? _persistenceError;
  PageController? _pageController;
  bool? _lastIsDesktop;
  int _currentPage = 0;
  late final ValueNotifier<double> _pagePosition = ValueNotifier(0.0);
  final Set<String> _surveySelections = <String>{};
  bool _showAuthEntrance = false;

  @override
  void initState() {
    super.initState();
    _checkDeepLink();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isDesktop =
        MediaQuery.sizeOf(context).width > app_colors.desktopBreakpoint;
    if (_pageController == null || _lastIsDesktop != isDesktop) {
      final oldController = _pageController;
      final initialPage = _currentPage.clamp(0, _pageCount - 1);
      final controller = PageController(
        initialPage: initialPage,
        viewportFraction: isDesktop ? 0.52 : 0.88,
      );
      controller.addListener(() {
        if (controller.page != null) {
          final page = controller.page!.round();
          if (page != _currentPage) {
            setState(() => _currentPage = page);
          }
          _pagePosition.value = controller.page!;
        }
      });
      _pageController = controller;
      _lastIsDesktop = isDesktop;
      oldController?.dispose();
    }
  }

  Future<void> _checkDeepLink() async {
    final deepLinkPage = await OnboardingFlags.getDeepLinkPage();
    if (deepLinkPage != null &&
        deepLinkPage >= 0 &&
        deepLinkPage < _pageCount) {
      await Future.delayed(const Duration(milliseconds: 100));
      final controller = _pageController;
      if (controller == null || !controller.hasClients) return;
      if (mounted && !reduceMotionOf(context)) {
        await controller.animateToPage(
          deepLinkPage,
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutBack,
        );
      } else if (mounted) {
        controller.jumpToPage(deepLinkPage);
      }
    }
  }

  @override
  void dispose() {
    _pageController?.dispose();
    _pagePosition.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    if (_continuing) return;
    
    // Page 4 (final non-auth page) -> show auth entrance
    if (_currentPage == _pageCount - 1) {
      if (_surveySelections.isNotEmpty) {
        try {
          await OnboardingFlags.setSurveySelections(_surveySelections.toList());
          await markOnboardingComplete();
        } catch (e) {
          if (mounted) {
            setState(() {
              _persistenceError = 'Could not save selections. Please try again.';
            });
          }
          return;
        }
      } else {
        await markOnboardingComplete();
      }
      
      OnboardingAnalytics.logEvent(
        OnboardingAnalytics.eventComplete,
        params: {'final_page': _currentPage},
      );
      
      if (mounted) {
        setState(() => _showAuthEntrance = true);
      }
      return;
    }
    
    setState(() {
      _continuing = true;
      _persistenceError = null;
    });
    try {
      if (_surveySelections.isNotEmpty) {
        await OnboardingFlags.setSurveySelections(_surveySelections.toList());
      }
      await markOnboardingComplete();
    } catch (e) {
      if (mounted) {
        setState(() {
          _persistenceError =
              'Could not save onboarding status. Please try again.';
          _continuing = false;
        });
      }
      return;
    }
    OnboardingAnalytics.logEvent(
      OnboardingAnalytics.eventComplete,
      params: {'final_page': _currentPage},
    );
    if (mounted && !reduceMotionOf(context)) {
      _showConfetti();
      await Future.delayed(const Duration(milliseconds: 600));
    }
    if (mounted) context.go('/login');
  }

  void _showConfetti() {
    final overlay = Overlay.of(context);
    final entry = OverlayEntry(
      builder: (context) => const _ConfettiBurst(),
    );
    overlay.insert(entry);
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (entry.mounted) entry.remove();
    });
  }

  void _nextPage() {
    final controller = _pageController;
    if (_currentPage < _pageCount - 1 && controller != null) {
      if (reduceMotionOf(context)) {
        controller.jumpToPage(_currentPage + 1);
        OnboardingAnalytics.logEvent(
          OnboardingAnalytics.eventNext,
          params: {'from_page': _currentPage},
        );
        return;
      }
      controller.nextPage(
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutBack,
      );
    }
    OnboardingAnalytics.logEvent(
      OnboardingAnalytics.eventNext,
      params: {'from_page': _currentPage},
    );
  }

  void _jumpOrAnimateTo(int page) {
    final controller = _pageController;
    if (controller == null || !controller.hasClients) return;
    if (reduceMotionOf(context)) {
      controller.jumpToPage(page);
    } else {
      controller.animateToPage(
        page,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutBack,
      );
    }
    OnboardingAnalytics.logEvent(
      OnboardingAnalytics.eventPageView,
      params: {'page': page},
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Main onboarding pages
        if (!_showAuthEntrance)
          Scaffold(
            backgroundColor: Theme.of(context).colorScheme.surface,
            body: AuthBackdrop(
              child: SafeArea(
                child: Stack(
                  children: [
                    // Page content
                    Center(
                      child: PageView(
                        controller: _pageController,
                        physics: const ClampingScrollPhysics(),
                        onPageChanged: (page) {
                          setState(() => _currentPage = page);
                          OnboardingAnalytics.logEvent(
                            OnboardingAnalytics.eventPageView,
                            params: {'page': page},
                          );
                        },
                        children: [
                          // Page 0: Premium Intro
                          _PremiumOnboardingCard(
                            pageIndex: 0,
                            pagePosition: _pagePosition,
                            onTap: () => _jumpOrAnimateTo(0),
                            child: const PremiumIntroPage(),
                          ),
                          // Page 1: Conversations Demo
                          _PremiumOnboardingCard(
                            pageIndex: 1,
                            pagePosition: _pagePosition,
                            onTap: () => _jumpOrAnimateTo(1),
                            child: const ConversationsDemoPage(),
                          ),
                          // Page 2: Features Showcase
                          _PremiumOnboardingCard(
                            pageIndex: 2,
                            pagePosition: _pagePosition,
                            onTap: () => _jumpOrAnimateTo(2),
                            child: const FeaturesShowcasePage(),
                          ),
                          // Page 3: Personalization Survey
                          _PremiumOnboardingCard(
                            pageIndex: 3,
                            pagePosition: _pagePosition,
                            onTap: () => _jumpOrAnimateTo(3),
                            child: PersonalizationSurveyPage(
                              selections: _surveySelections,
                              onToggle: (option) {
                                setState(() {
                                  if (!_surveySelections.add(option)) {
                                    _surveySelections.remove(option);
                                  }
                                });
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Bottom controls
                    _buildControls(),
                  ],
                ),
              ),
            ),
          ),

        // Auth entrance page overlay
        if (_showAuthEntrance)
          Positioned.fill(
            child: AuthEntrancePage(
              onSignIn: () => context.go('/login'),
              onSignUp: () => context.go('/login'),
            ),
          ),
      ],
    );
  }

  Widget _buildControls() {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Page indicators
              PremiumPageIndicator(
                currentPage: _currentPage,
                pageCount: _pageCount,
                onPageTap: _jumpOrAnimateTo,
              ),
              const SizedBox(height: 20),
              // Navigation button
              LayoutBuilder(
                builder: (context, constraints) {
                  final isDesktop = constraints.maxWidth > app_colors.desktopBreakpoint;
                  final maxContentWidth = 420.0;
                  return Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: isDesktop ? maxContentWidth : double.infinity),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Primary CTA
                          PremiumButton(
                            onPressed: _pendingAction ? null : _nextPageOrContinue,
                            label: _getButtonText(),
                            icon: _getButtonIcon(),
                            loading: _continuing || _pendingAction,
                          ),
                          const SizedBox(height: 10),
                          // Skip link (only on non-final pages)
                          if (_currentPage < _pageCount - 1)
                            TextButton(
                              onPressed: _pendingAction ? null : () {
                                OnboardingAnalytics.logEvent(
                                  OnboardingAnalytics.eventSkip,
                                  params: {'skipped_at_page': _currentPage},
                                );
                                // Direct to login
                                context.go('/login');
                              },
                              child: Text(
                                'Skip to sign in',
                                style: AppText.button.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          if (_currentPage == _pageCount - 1) ...[
                            const SizedBox(height: 10),
                            // Direct "Let's go" action for final page
                            PremiumButton(
                              onPressed: _continuing ? null : _continue,
                              label: "Let's go",
                              icon: Icons.rocket_launch_rounded,
                            ),
                          ],
                          // Error state
                          if (_persistenceError != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.error.withValues(alpha: 0.10),
                                  border: Border.all(
                                    color: Theme.of(context).colorScheme.error.withValues(alpha: 0.35)
                                  ),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Row(
                                  children: [
                                    Icon(Icons.error_outline,
                                        color: Theme.of(context).colorScheme.error,
                                        size: 20),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        _persistenceError!,
                                        style: TextStyle(
                                          color: Theme.of(context).colorScheme.error,
                                          fontSize: 13,
                                          height: 1.35,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool get _pendingAction => _continuing;

  void _nextPageOrContinue() {
    if (_currentPage < _pageCount - 1) {
      _nextPage();
    } else {
      _continue();
    }
  }

  String _getButtonText() {
    if (_continuing) return '';
    return switch (_currentPage) {
      0 => 'Show me groups',
      1 => 'See features',
      2 => 'Personalize',
      _ => "Let's go",
    };
  }

  IconData? _getButtonIcon() {
    return switch (_currentPage) {
      0 => Icons.group_add_rounded,
      1 => Icons.star_rounded,
      2 => Icons.tune_rounded,
      _ => Icons.rocket_launch_rounded,
    };
  }
}

/// Premium 3D carousel card wrapper for onboarding pages.
class _PremiumOnboardingCard extends StatelessWidget {
  const _PremiumOnboardingCard({
    required this.pageIndex,
    required this.pagePosition,
    required this.onTap,
    required this.child,
  });

  final int pageIndex;
  final ValueNotifier<double> pagePosition;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotionOf(context);
    return ValueListenableBuilder<double>(
      valueListenable: pagePosition,
      builder: (context, position, _) {
        final delta = (position - pageIndex).clamp(-1.5, 1.5);
        final absDelta = delta.abs();
        final isActive = absDelta < 0.35;

        final matrix = Matrix4.identity();
        if (!reduce) {
          matrix
            ..setEntry(3, 2, 0.0015)
            ..rotateY(delta * 0.45);
        }

        final scale = reduce ? 1.0 : (1.0 - absDelta * 0.16).clamp(0.80, 1.0);
        final opacity = reduce ? 1.0 : (1.0 - absDelta * 0.4).clamp(0.50, 1.0);
        final translateY = reduce ? 0.0 : absDelta * 16.0;

        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: isActive ? null : onTap,
          child: Transform.translate(
            offset: Offset(0, translateY),
            child: Transform(
              alignment: Alignment.center,
              transform: matrix,
              child: Transform.scale(
                scale: scale,
                child: Opacity(
                  opacity: opacity,
                  child: Container(
                    margin: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .surface
                          .withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.primary.withValues(alpha: isActive ? 0.25 : 0.08),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isActive ? 0.35 : 0.15),
                          blurRadius: isActive ? 40 : 18,
                          offset: Offset(0, isActive ? 20 : 10),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(32),
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Lightweight confetti burst for onboarding completion.
class _ConfettiBurst extends StatefulWidget {
  const _ConfettiBurst();

  @override
  State<_ConfettiBurst> createState() => _ConfettiBurstState();
}

class _ConfettiBurstState extends State<_ConfettiBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );

  static final _random = math.Random();
  late final List<_ConfettiPiece> _pieces = List.generate(50, (i) {
    return _ConfettiPiece(
      color: [
        Theme.of(context).colorScheme.primary,
        Theme.of(context).colorScheme.primary.withValues(alpha: 0.8),
        const Color(0xFF00E676),
        const Color(0xFF64B5F6),
        const Color(0xFFFFB74D),
      ][_random.nextInt(5)],
      startX: _random.nextDouble(),
      rotationSpeed: (_random.nextDouble() - 0.5) * 4,
      fallSpeed: 0.4 + _random.nextDouble() * 0.6,
      drift: (_random.nextDouble() - 0.5) * 0.25,
      size: 5 + _random.nextDouble() * 5,
    );
  });

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return CustomPaint(
          size: Size.infinite,
          painter: _ConfettiPainter(
            progress: _controller.value,
            pieces: _pieces,
          ),
        );
      },
    );
  }
}

class _ConfettiPiece {
  _ConfettiPiece({
    required this.color,
    required this.startX,
    required this.rotationSpeed,
    required this.fallSpeed,
    required this.drift,
    required this.size,
  });

  final Color color;
  final double startX;
  final double rotationSpeed;
  final double fallSpeed;
  final double drift;
  final double size;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter({required this.progress, required this.pieces});

  final double progress;
  final List<_ConfettiPiece> pieces;

  @override
  void paint(Canvas canvas, Size size) {
    for (final piece in pieces) {
      final y = progress * (size.height + piece.size * 2);
      final x = piece.startX * size.width + piece.drift * y;
      final rotation = progress * piece.rotationSpeed * math.pi * 4;

      canvas.save();
      canvas.translate(x, -piece.size + y);
      canvas.rotate(rotation);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: piece.size,
            height: piece.size * 0.4,
          ),
          Radius.circular(piece.size * 0.1),
        ),
        Paint()..color = piece.color,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}