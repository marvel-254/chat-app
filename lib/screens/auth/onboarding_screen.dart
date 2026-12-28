import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../theme/app_colors.dart' as app_colors;
import '../../theme/app_text.dart';
import '../../theme/bro_visual.dart';
import '../../ui/motion.dart';
import '../../services/onboarding_flags.dart';
import 'onboarding/onboarding_art.dart';
import 'onboarding/onboarding_auth_prompt.dart';
import 'onboarding/onboarding_chrome.dart';
import 'onboarding/onboarding_step_page.dart';
import 'onboarding/onboarding_survey_page.dart';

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

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  static const int _pageCount = 4; // 3 steps + survey

  late final PageController _pageController;
  bool _continuing = false;
  bool _showAuthEntrance = false;
  String? _persistenceError;
  int _currentPage = 0;
  final Set<String> _surveySelections = <String>{};

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _checkDeepLink();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _checkDeepLink() async {
    final deepLinkPage = await OnboardingFlags.getDeepLinkPage();
    if (deepLinkPage == null ||
        deepLinkPage < 0 ||
        deepLinkPage >= _pageCount) {
      return;
    }
    await Future.delayed(const Duration(milliseconds: 100));
    if (!mounted || !_pageController.hasClients) return;
    if (reduceMotionOf(context)) {
      _pageController.jumpToPage(deepLinkPage);
    } else {
      await _pageController.animateToPage(
        deepLinkPage,
        duration: OnboardingMotion.page,
        curve: OnboardingMotion.curve,
      );
    }
  }

  Future<void> _completeAndEnterAuth() async {
    if (_continuing) return;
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
          _persistenceError = 'Could not save onboarding status. Please try again.';
          _continuing = false;
        });
      }
      return;
    }

    OnboardingAnalytics.logEvent(
      OnboardingAnalytics.eventComplete,
      params: {'final_page': _currentPage},
    );

    if (!mounted) return;
    setState(() {
      _continuing = false;
      _showAuthEntrance = true;
    });
  }

  Future<void> _skip() async {
    if (_continuing) return;
    OnboardingAnalytics.logEvent(
      OnboardingAnalytics.eventSkip,
      params: {'skipped_at_page': _currentPage},
    );
    setState(() {
      _continuing = true;
      _persistenceError = null;
    });
    try {
      await markOnboardingComplete();
    } catch (e) {
      if (mounted) {
        setState(() {
          _persistenceError = 'Could not save onboarding status. Please try again.';
          _continuing = false;
        });
      }
      return;
    }
    if (mounted) context.go('/login');
  }

  void _nextPage() {
    if (_currentPage >= _pageCount - 1 || !_pageController.hasClients) return;
    if (reduceMotionOf(context)) {
      _pageController.jumpToPage(_currentPage + 1);
    } else {
      _pageController.nextPage(
        duration: OnboardingMotion.page,
        curve: OnboardingMotion.curve,
      );
    }
    OnboardingAnalytics.logEvent(
      OnboardingAnalytics.eventNext,
      params: {'from_page': _currentPage},
    );
  }

  void _prevPage() {
    if (_currentPage <= 0 || !_pageController.hasClients) return;
    if (reduceMotionOf(context)) {
      _pageController.jumpToPage(_currentPage - 1);
    } else {
      _pageController.previousPage(
        duration: OnboardingMotion.page,
        curve: OnboardingMotion.curve,
      );
    }
  }

  void _jumpOrAnimateTo(int page) {
    if (page < 0 || page >= _pageCount || !_pageController.hasClients) return;
    if (reduceMotionOf(context)) {
      _pageController.jumpToPage(page);
    } else {
      _pageController.animateToPage(
        page,
        duration: OnboardingMotion.page,
        curve: OnboardingMotion.curve,
      );
    }
    OnboardingAnalytics.logEvent(
      OnboardingAnalytics.eventPageView,
      params: {'page': page},
    );
  }

  void _nextPageOrContinue() {
    if (_currentPage < _pageCount - 1) {
      _nextPage();
    } else {
      _completeAndEnterAuth();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;

    return Stack(
      children: [
        if (!_showAuthEntrance)
          Scaffold(
            backgroundColor: dark ? app_colors.P.bg : app_colors.P.lightBg,
            body: OnboardingCanvas(
              child: SafeArea(
                child: CallbackShortcuts(
                  bindings: <ShortcutActivator, VoidCallback>{
                    const SingleActivator(LogicalKeyboardKey.arrowRight):
                        _nextPageOrContinue,
                    const SingleActivator(LogicalKeyboardKey.arrowLeft):
                        _prevPage,
                  },
                  child: Focus(
                    autofocus: true,
                    child: Column(
                      children: [
                        OnboardingTopBar(
                          canGoBack: _currentPage > 0,
                          onBack: _continuing ? () {} : _prevPage,
                          showSkip: _currentPage < _pageCount - 1,
                          onSkip: _continuing ? () {} : _skip,
                          busy: _continuing,
                        ),
                        Expanded(
                          child: ScrollConfiguration(
                            behavior: ScrollConfiguration.of(context).copyWith(
                              dragDevices: const {
                                PointerDeviceKind.touch,
                                PointerDeviceKind.mouse,
                                PointerDeviceKind.trackpad,
                                PointerDeviceKind.stylus,
                              },
                            ),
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
                                const OnboardingStepPage(
                                  eyebrow: 'YOUR PEOPLE, CLOSER',
                                  title: 'For the people who feel like home.',
                                  subtitle:
                                      'A calmer corner of your phone for your favorite conversations.',
                                  art: OnboardingArtKind.talk,
                                ),
                                const OnboardingStepPage(
                                  eyebrow: 'YOUR CIRCLE, YOUR RULES',
                                  title: 'Your circle. Your rules.',
                                  subtitle:
                                      'Share moments with the people who matter most — no noise, no strangers.',
                                  art: OnboardingArtKind.circle,
                                ),
                                const OnboardingStepPage(
                                  eyebrow: 'FAST & PERSONAL',
                                  title: 'Fast. Personal. Yours.',
                                  subtitle:
                                      'Messages for your circle — quick to deliver, quiet by default.',
                                  art: OnboardingArtKind.signal,
                                ),
                                OnboardingSurveyPage(
                                  selections: _surveySelections,
                                  onToggle: (id) {
                                    setState(() {
                                      if (!_surveySelections.add(id)) {
                                        _surveySelections.remove(id);
                                      }
                                    });
                                  },
                                  onSkip: _continuing ? null : _completeAndEnterAuth,
                                  busy: _continuing,
                                ),
                              ],
                            ),
                          ),
                        ),
                        _buildBottomBar(theme),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (_showAuthEntrance)
          Positioned.fill(
            child: OnboardingAuthPrompt(
              onSignIn: () => context.go('/login'),
              onSignUp: () => context.go('/login'),
            ),
          ),
      ],
    );
  }

  Widget _buildBottomBar(ThemeData theme) {
    final isLast = _currentPage == _pageCount - 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              OnboardingProgress(
                currentPage: _currentPage,
                pageCount: _pageCount,
                onPageTap: _jumpOrAnimateTo,
              ),
              const SizedBox(height: BroSpacing.sm),
              OnboardingPrimaryButton(
                key: const Key('onboarding-cta'),
                label: isLast
                    ? 'Finish setup'
                    : (_currentPage == 2 ? 'Continue' : 'Next'),
                onPressed: _continuing ? null : _nextPageOrContinue,
                loading: _continuing,
                icon: Icons.arrow_forward_rounded,
              ),
              const SizedBox(height: BroSpacing.xs),
              Text(
                'Free to use · no ads · no tracking',
                textAlign: TextAlign.center,
                style: AppText.caption(theme).copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (_persistenceError != null) ...[
                const SizedBox(height: 12),
                OnboardingErrorCard(message: _persistenceError!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
