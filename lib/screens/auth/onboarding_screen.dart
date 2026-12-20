import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../theme/app_text.dart';
import '../../ui/motion.dart';
import '../../ui/auth_backdrop.dart';
import '../../services/onboarding_flags.dart';
import 'widgets/auth_prop.dart';
import 'widgets/bro_wordmark.dart';
import '../../theme/app_colors.dart' as app_colors;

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

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen>
    with SingleTickerProviderStateMixin {
  static const int _pageCount = 4;
  bool _continuing = false;
  String? _persistenceError;
  PageController? _pageController;
  bool? _lastIsDesktop;
  int _currentPage = 0;
  late final ValueNotifier<double> _pagePosition = ValueNotifier(0.0);
  final Set<String> _surveySelections = <String>{};
  final Set<String> _permissionSelections = <String>{};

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
        viewportFraction: isDesktop ? 0.48 : 0.84,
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
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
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
    setState(() {
      _continuing = true;
      _persistenceError = null;
    });
    try {
      if (_surveySelections.isNotEmpty || _permissionSelections.isNotEmpty) {
        await OnboardingFlags.setSurveySelections(_surveySelections.toList());
        await OnboardingFlags.setPermissionSelections(
            _permissionSelections.toList());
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
        return;
      }
      controller.nextPage(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    } else {
      _continue();
    }
    OnboardingAnalytics.logEvent(
      OnboardingAnalytics.eventNext,
      params: {'from_page': _currentPage},
    );
  }

  void _previousPage() {
    final controller = _pageController;
    if (_currentPage > 0 && controller != null) {
      if (reduceMotionOf(context)) {
        controller.jumpToPage(_currentPage - 1);
        return;
      }
      controller.previousPage(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _jumpOrAnimateTo(int page, bool reduceMotion) {
    final controller = _pageController;
    if (controller == null || !controller.hasClients) return;
    if (reduceMotion) {
      controller.jumpToPage(page);
    } else {
      controller.animateToPage(
        page,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotionOf(context);
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: AuthBackdrop(
        child: SafeArea(
          child: Stack(
            children: [
              // Top bar with wordmark and skip button
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const BroWordmark(),
                        TextButton.icon(
                          onPressed: () => goToSignIn(context),
                          icon: const Icon(Icons.skip_next_rounded, size: 18),
                          label: const Text('Skip to sign in'),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 12),
                            foregroundColor:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Clip prevents PageView's off-screen pages from intercepting taps
              // on siblings (e.g. the Skip button). With viewportFraction < 1, the
              // PageView positions children far off-screen, blocking taps on top bar.
              // Wrap PageView in LayoutBuilder + ConstrainedBox to keep the Stack
              // width bounded at the visible page area. Without this, the
              // PageView positions all 4 pages side-by-side (each ~640–900px
              // wide with viewportFraction 0.84), pushing the Stack boundary to
              // ~2250px. Off-screen PageView children then intercept tap hits
              // meant for siblings like the Skip button at x≈650.
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: AspectRatio(
                    aspectRatio: 1 / 1.18,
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
                        _SpeedPage(
                          pagePosition: _pagePosition,
                          onNext: () => _jumpOrAnimateTo(1, reduce),
                        ),
                        _SecurityPage(
                          pagePosition: _pagePosition,
                          onNext: () => _jumpOrAnimateTo(2, reduce),
                          onBack: () => _jumpOrAnimateTo(0, reduce),
                        ),
                        _CirclePage(
                          pagePosition: _pagePosition,
                          onSelect: () => _jumpOrAnimateTo(3, reduce),
                          onBack: () => _jumpOrAnimateTo(1, reduce),
                        ),
                        _SetupPage(
                          selections: _permissionSelections,
                          onToggle: (option) {
                            setState(() {
                              if (!_permissionSelections.add(option)) {
                                _permissionSelections.remove(option);
                              }
                            });
                          },
                          pagePosition: _pagePosition,
                          onJoin: _continue,
                          onBack: () => _jumpOrAnimateTo(2, reduce),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          container: true,
                          label: 'Page ${_currentPage + 1} of $_pageCount',
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: List.generate(
                              _pageCount,
                              (i) => Semantics(
                                button: true,
                                selected: _currentPage == i,
                                label: 'Go to page ${i + 1} of $_pageCount',
                                child: InkWell(
                                  onTap: () => _jumpOrAnimateTo(i, reduce),
                                  borderRadius: BorderRadius.circular(20),
                                  hoverColor: Theme.of(context)
                                      .colorScheme
                                      .primary
                                      .withValues(alpha: 0.08),
                                  focusColor: Theme.of(context)
                                      .colorScheme
                                      .primary
                                      .withValues(alpha: 0.15),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 18, horizontal: 8),
                                    child: _PageIndicatorDot(
                                      isActive: _currentPage == i,
                                      color:
                                          Theme.of(context).colorScheme.primary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: 20),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final isDesktop = constraints.maxWidth >
                                app_colors.desktopBreakpoint;
                            final maxContentWidth = 440.0;
                            final buttonWidth =
                                isDesktop ? maxContentWidth : double.infinity;
                            return Center(
                              child: ConstrainedBox(
                                constraints:
                                    BoxConstraints(maxWidth: buttonWidth),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      width: double.infinity,
                                      height: 56,
                                      child: ElevatedButton(
                                        onPressed:
                                            _continuing ? null : _nextPage,
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Theme.of(context)
                                              .colorScheme
                                              .primary,
                                          foregroundColor: Theme.of(context)
                                              .colorScheme
                                              .onPrimary,
                                          disabledBackgroundColor:
                                              Theme.of(context)
                                                  .colorScheme
                                                  .primary
                                                  .withValues(alpha: 0.7),
                                          shape: const StadiumBorder(),
                                          elevation: 0,
                                          animationDuration:
                                              const Duration(milliseconds: 200),
                                        ),
                                        child: _continuing
                                            ? SizedBox(
                                                width: 21,
                                                height: 21,
                                                child:
                                                    CircularProgressIndicator(
                                                  strokeWidth: 2.3,
                                                  color:
                                                      app_colors.P.darkOnAccent,
                                                ),
                                              )
                                            : Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  Text(
                                                    _getButtonText(),
                                                    style: AppText.button,
                                                  ),
                                                  SizedBox(width: 9),
                                                  Icon(
                                                    _getButtonIcon(),
                                                    size: 20,
                                                  ),
                                                ],
                                              ),
                                      ),
                                    ),
                                    if (_currentPage > 0) ...[
                                      SizedBox(height: 10),
                                      SizedBox(
                                        width: double.infinity,
                                        height: 48,
                                        child: OutlinedButton.icon(
                                          onPressed: _previousPage,
                                          icon: const Icon(Icons.arrow_back_rounded,
                                              size: 18),
                                          label: Text(
                                            'Back',
                                            style: AppText.button.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: Theme.of(context)
                                                .colorScheme
                                                .primary,
                                            side: BorderSide(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .primary,
                                              width: 1.5,
                                            ),
                                            shape: const StadiumBorder(),
                                          ),
                                        ),
                                      ),
                                    ],
                                    if (_currentPage == 0) ...[
                                      SizedBox(height: 10),
                                      SizedBox(
                                        width: double.infinity,
                                        height: 48,
                                        child: OutlinedButton.icon(
                                          onPressed: () => goToSignUp(context),
                                          icon: const Icon(
                                              Icons.person_add_rounded,
                                              size: 18),
                                          label: Text(
                                            'Create account',
                                            style: AppText.button.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: Theme.of(context)
                                                .colorScheme
                                                .primary,
                                            side: BorderSide(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .primary,
                                              width: 1.5,
                                            ),
                                            shape: const StadiumBorder(),
                                          ),
                                        ),
                                      ),
                                    ],
                                    SizedBox(height: 10),
                                    if (_persistenceError != null)
                                      Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.all(12),
                                        margin:
                                            const EdgeInsets.only(bottom: 10),
                                        decoration: BoxDecoration(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error
                                              .withValues(alpha: 0.10),
                                          border: Border.all(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .error
                                                  .withValues(alpha: 0.35)),
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Icon(Icons.error_outline,
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .error,
                                                size: 20),
                                            SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                _persistenceError!,
                                                style: TextStyle(
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .error,
                                                  fontSize: 13,
                                                  height: 1.35,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    Center(
                                      child: Text(
                                        'Create an account or sign in · free, no ads',
                                        style: AppText.caption.copyWith(
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: 0.2,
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
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _getButtonText() {
    switch (_currentPage) {
      case 0:
        return 'Get started';
      case 1:
        return 'Next';
      case 2:
        return 'Choose your block';
      case 3:
        return 'Join your block';
      default:
        return 'Next';
    }
  }

  IconData _getButtonIcon() {
    switch (_currentPage) {
      case 0:
        return Icons.arrow_forward_rounded;
      case 1:
        return Icons.arrow_forward_rounded;
      case 2:
        return Icons.location_city_rounded;
      case 3:
        return Icons.rocket_launch_rounded;
      default:
        return Icons.arrow_forward_rounded;
    }
  }
}

class _SpeedPage extends StatefulWidget {
  const _SpeedPage({
    required this.pagePosition,
    required this.onNext,
  });

  final ValueNotifier<double> pagePosition;
  final VoidCallback onNext;

  @override
  State<_SpeedPage> createState() => _SpeedPageState();
}

class _SpeedPageState extends State<_SpeedPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fadeController;
  late final ValueNotifier<String> _typewriterText = ValueNotifier('');
  static const _fullText = "tsup bro are you ready?";
  static const _charDuration = Duration(milliseconds: 42);

  late final Animation<double> _fadeHeadline;
  late final Animation<double> _slideHeadline;
  late final Animation<double> _fadeSubhead;
  late final Animation<double> _slideSubhead;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: _fullText.length * 42),
    );

    // Typewriter: reveal one character at a time
    int charIndex = 0;
    _timer = Timer.periodic(_charDuration, (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (charIndex < _fullText.length) {
        _typewriterText.value = _fullText.substring(0, charIndex + 1);
        charIndex++;
      } else {
        timer.cancel();
      }
    });

    _fadeHeadline = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _fadeController, curve: const Interval(0.0, 0.5)),
    );
    _slideHeadline = Tween<double>(begin: 30, end: 0).animate(
      CurvedAnimation(parent: _fadeController, curve: const Interval(0.0, 0.5)),
    );
    _fadeSubhead = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _fadeController, curve: const Interval(0.3, 0.7)),
    );
    _slideSubhead = Tween<double>(begin: 25, end: 0).animate(
      CurvedAnimation(parent: _fadeController, curve: const Interval(0.3, 0.7)),
    );

    _fadeController.forward();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _fadeController.dispose();
    _typewriterText.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 680;
        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 96, 20, 148),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 440,
                minHeight: math.max(0, constraints.maxHeight - 96 - 148),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedBuilder(
                    animation: _slideHeadline,
                    builder: (context, child) => Transform.translate(
                      offset: Offset(0, _slideHeadline.value),
                      child: child,
                    ),
                    child: FadeTransition(
                      opacity: _fadeHeadline,
                      child: ValueListenableBuilder<String>(
                        valueListenable: _typewriterText,
                        builder: (context, text, _) => Text(
                          text,
                          style: compact
                              ? AppText.displayLG.copyWith(fontWeight: FontWeight.w600)
                              : AppText.displayXL.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: 10),
                  AnimatedBuilder(
                    animation: _slideSubhead,
                    builder: (context, child) => Transform.translate(
                      offset: Offset(0, _slideSubhead.value),
                      child: child,
                    ),
                    child: FadeTransition(
                      opacity: _fadeSubhead,
                      child: Text(
                        'Private chat for your crew. No ads. No algorithms.',
                        style: AppText.body.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: compact ? 16 : 28),
                  SizedBox(
                    height: 278,
                    width: double.infinity,
                    child: Center(
                      child: ValueListenableBuilder<double>(
                        valueListenable: widget.pagePosition,
                        builder: (context, position, _) {
                          return _PropArtwork(
                            asset: AuthArt.chatNew,
                            aspectRatio: AuthArt.chatNewAspect,
                            height: 214,
                            pageIndex: 0,
                            pagePosition: widget.pagePosition,
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SecurityPage extends StatefulWidget {
  const _SecurityPage({
    required this.pagePosition,
    required this.onNext,
    required this.onBack,
  });

  final ValueNotifier<double> pagePosition;
  final VoidCallback onNext;
  final VoidCallback onBack;

  @override
  State<_SecurityPage> createState() => _SecurityPageState();
}

class _SecurityPageState extends State<_SecurityPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fadeController;
  late final Animation<double> _fadeHeadline;
  late final Animation<double> _slideHeadline;
  late final Animation<double> _fadeSubhead;
  late final Animation<double> _slideSubhead;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );

    _fadeHeadline = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _fadeController, curve: const Interval(0.0, 0.4)),
    );
    _slideHeadline = Tween<double>(begin: 30, end: 0).animate(
      CurvedAnimation(parent: _fadeController, curve: const Interval(0.0, 0.4)),
    );
    _fadeSubhead = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _fadeController, curve: const Interval(0.25, 0.65)),
    );
    _slideSubhead = Tween<double>(begin: 20, end: 0).animate(
      CurvedAnimation(parent: _fadeController, curve: const Interval(0.25, 0.65)),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotionOf(context)) {
      _fadeController.value = 1;
    } else if (!_fadeController.isAnimating) {
      _fadeController.forward();
    }
  }

  @override
  void dispose() {
    _fadeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 680;

        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 96, 20, 148),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 440,
                minHeight: math.max(0, constraints.maxHeight - 96 - 148),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedBuilder(
                    animation: _slideHeadline,
                    builder: (context, child) => Transform.translate(
                      offset: Offset(0, _slideHeadline.value),
                      child: child,
                    ),
                    child: FadeTransition(
                      opacity: _fadeHeadline,
                      child: Text(
                        'Private & Encrypted',
                        style: compact
                            ? AppText.displayLG.copyWith(fontWeight: FontWeight.w600)
                            : AppText.displayXL.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  SizedBox(height: 10),
                  AnimatedBuilder(
                    animation: _slideSubhead,
                    builder: (context, child) => Transform.translate(
                      offset: Offset(0, _slideSubhead.value),
                      child: child,
                    ),
                    child: FadeTransition(
                      opacity: _fadeSubhead,
                      child: Text(
                        'Locked down for your crew. Every message and voice note is encrypted end-to-end, and never leaves your device without your permission.',
                        style: AppText.body.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: compact ? 16 : 28),
                  SizedBox(
                    height: 278,
                    width: double.infinity,
                    child: Center(
                      child: ValueListenableBuilder<double>(
                        valueListenable: widget.pagePosition,
                        builder: (context, position, _) {
                          return _PropArtwork(
                            asset: AuthArt.boltNew,
                            aspectRatio: AuthArt.boltNewAspect,
                            height: 232,
                            pageIndex: 1,
                            pagePosition: widget.pagePosition,
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CirclePage extends StatefulWidget {
  const _CirclePage({
    required this.pagePosition,
    required this.onSelect,
    required this.onBack,
  });

  final ValueNotifier<double> pagePosition;
  final VoidCallback onSelect;
  final VoidCallback onBack;

  @override
  State<_CirclePage> createState() => _CirclePageState();
}

class _CirclePageState extends State<_CirclePage> {
  static const _headline = "Local Block & Circle";
  static const _subhead = "Join neighborhood rooms, catch local drops, and connect with your closest crew.";
  static const _charDuration = Duration(milliseconds: 42);

  Timer? _headlineTimer;
  Timer? _subheadTimer;

  late final ValueNotifier<String> _headlineValue = ValueNotifier('');
  late final ValueNotifier<String> _subheadValue = ValueNotifier('');

  @override
  void initState() {
    super.initState();

    // Typewriter for headline (staggered: starts at t=0)
    int headIdx = 0;
    _headlineTimer = Timer.periodic(_charDuration, (hTimer) {
      if (!mounted) { hTimer.cancel(); return; }
      if (headIdx < _headline.length) {
        _headlineValue.value = _headline.substring(0, headIdx + 1);
        headIdx++;
      } else {
        hTimer.cancel();
      }
    });

    // Typewriter for subhead (starts after headline completes, + pause)
    Future.delayed(Duration(milliseconds: _headline.length * 42 + 120), () {
      if (!mounted) return;
      int subIdx = 0;
      _subheadTimer = Timer.periodic(_charDuration, (sTimer) {
        if (!mounted) { sTimer.cancel(); return; }
        if (subIdx < _subhead.length) {
          _subheadValue.value = _subhead.substring(0, subIdx + 1);
          subIdx++;
        } else {
          sTimer.cancel();
        }
      });
    });
  }

  @override
  void dispose() {
    _headlineTimer?.cancel();
    _subheadTimer?.cancel();
    _headlineValue.dispose();
    _subheadValue.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 680;

        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 96, 20, 148),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 440,
                minHeight: math.max(0, constraints.maxHeight - 96 - 148),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ValueListenableBuilder<String>(
                    valueListenable: _headlineValue,
                    builder: (context, text, _) => Text(
                      text,
                      style: compact
                          ? AppText.displayLG.copyWith(fontWeight: FontWeight.w600)
                          : AppText.displayXL.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  SizedBox(height: 10),
                  ValueListenableBuilder<String>(
                    valueListenable: _subheadValue,
                    builder: (context, text, _) => Text(
                      text,
                      style: AppText.body.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  SizedBox(height: compact ? 16 : 28),
                  SizedBox(
                    height: 278,
                    width: double.infinity,
                    child: Center(
                      child: ValueListenableBuilder<double>(
                        valueListenable: widget.pagePosition,
                        builder: (context, position, _) {
                          return _PropArtwork(
                            asset: AuthArt.circleNew,
                            aspectRatio: AuthArt.circleNewAspect,
                            height: 232,
                            pageIndex: 2,
                            pagePosition: widget.pagePosition,
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SetupPage extends StatefulWidget {
  const _SetupPage({
    required this.selections,
    required this.onToggle,
    required this.pagePosition,
    required this.onJoin,
    required this.onBack,
  });

  final Set<String> selections;
  final ValueChanged<String> onToggle;
  final ValueNotifier<double> pagePosition;
  final VoidCallback onJoin;
  final VoidCallback onBack;

  @override
  State<_SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<_SetupPage> {
  late String _selectedNeighborhood;

  static const _neighborhoods = [
    'Williamsburg',
    'Bushwick',
    'Lower East Side',
    'Greenpoint',
    'Bed-Stuy',
  ];

  @override
  void initState() {
    super.initState();
    _selectedNeighborhood = 'Williamsburg';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.selections.add('williamsburg');
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 720;

        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 40, 20, 148),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'SETUP YOUR SPACE',
                      style: AppText.caption.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ),
                  SizedBox(height: 24),
                  Text(
                    'Choose your block',
                    style: compact
                        ? AppText.displayLG.copyWith(fontWeight: FontWeight.w600)
                        : AppText.displayXL.copyWith(fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Pick what matters most so we can set up your first groups.',
                    style: AppText.body.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  SizedBox(height: 24),
                  // Street Pass card
                  Container(
                    padding: const EdgeInsets.all(16),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.95),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outline,
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 48,
                          height: 48,
                          child: AuthProp(
                            asset: AuthArt.logo,
                            aspectRatio: AuthArt.logoAspect,
                            height: 48,
                            glow: 0.8,
                          ),
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'STREET PASS',
                                style: AppText.body.copyWith(
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.5,
                                ),
                              ),
                              Text(
                                'Connect with your local crew',
                                style: AppText.caption.copyWith(
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 16),
                  // Location permission toggle
                  _PermissionToggle(
                    title: 'Precise Location',
                    description:
                        'Share your exact location with trusted friends in groups.',
                    initialValue: true,
                    onChanged: (value) => widget.onToggle('precise_location'),
                  ),
                  SizedBox(height: 12),
                  // Nearby devices toggle
                  _PermissionToggle(
                    title: 'Nearby Devices',
                    description:
                        'Discover and connect with other BRO users nearby.',
                    initialValue: false,
                    onChanged: (value) => widget.onToggle('nearby_devices'),
                  ),
                  SizedBox(height: 20),
                  // Neighborhood chips
                  Text(
                    'Your neighborhood',
                    style: AppText.body.copyWith(
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _neighborhoods.map((neighborhood) {
                      final selected = _selectedNeighborhood == neighborhood;
                      return FilterChip(
                        selected: selected,
                        label: Text(neighborhood),
                        onSelected: (isSelected) {
                          setState(() {
                            if (isSelected) {
                              _selectedNeighborhood = neighborhood;
                              widget.selections.add(neighborhood.toLowerCase().replaceAll(' ', '_'));
                            }
                          });
                        },
                       selectedColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.15),
                        labelStyle: TextStyle(
                          color: selected
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.onSurface,
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                        ),
                        backgroundColor:
                            Theme.of(context).colorScheme.surface,
                        side: BorderSide(
                          color: selected
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.outline.withValues(alpha: 0.3),
                        ),
                      );
                    }).toList(),
                  ),
                  SizedBox(height: 24),
                  // Join button
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: FilledButton(
                      onPressed: widget.onJoin,
                      style: FilledButton.styleFrom(
                        backgroundColor:
                            Theme.of(context).colorScheme.primary,
                        foregroundColor:
                            Theme.of(context).colorScheme.onPrimary,
                        shape: const StadiumBorder(),
                        elevation: 0,
                      ),
                      child: const Text(
                        'Join your block',
                        style: AppText.button,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PermissionToggle extends StatelessWidget {
  const _PermissionToggle({
    required this.title,
    required this.description,
    required this.initialValue,
    required this.onChanged,
  });

  final String title;
  final String description;
  final bool initialValue;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$title toggle, currently ${initialValue ? "on" : "off"}',
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppText.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  description,
                  style: AppText.caption.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: initialValue,
            onChanged: onChanged,
            activeThumbColor: Theme.of(context).colorScheme.primary,
          ),
        ],
      ),
    );
  }
}

class _PropArtwork extends StatelessWidget {
  const _PropArtwork({
    required this.asset,
    required this.aspectRatio,
    required this.height,
    this.pageIndex = 0,
    this.pagePosition,
  });

  final String asset;
  final double aspectRatio;
  final double height;
  final int pageIndex;
  final ValueNotifier<double>? pagePosition;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 278,
      width: double.infinity,
      child: Center(
        child: ValueListenableBuilder<double>(
          valueListenable: pagePosition ?? ValueNotifier(0.0),
          builder: (context, position, _) {
            final delta = (position - pageIndex).clamp(-1.0, 1.0);
            final parallaxX = delta * 30;
            return Transform.translate(
              offset: Offset(parallaxX, 0),
              child: _buildProp(context),
            );
          },
        ),
      ),
    );
  }

  Widget _buildProp(BuildContext context) {
    return AuthProp(
      asset: asset,
      height: height,
      aspectRatio: aspectRatio,
      floatAmplitude: 5,
      yawAmplitude: 0.05,
      parallax: 12,
    );
  }
}

class _PageIndicatorDot extends StatefulWidget {
  const _PageIndicatorDot({
    required this.isActive,
    required this.color,
  });

  final bool isActive;
  final Color color;

  @override
  State<_PageIndicatorDot> createState() => _PageIndicatorDotState();
}

class _PageIndicatorDotState extends State<_PageIndicatorDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  late final Animation<double> _pulse = Tween<double>(begin: 1.0, end: 1.15)
      .animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOutSine));

  @override
  void didUpdateWidget(covariant _PageIndicatorDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive != oldWidget.isActive) {
      if (widget.isActive && !reduceMotionOf(context)) {
        _controller.repeat(reverse: true);
      } else {
        _controller.stop();
        _controller.value = 0.0;
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isActive = widget.isActive && !reduceMotionOf(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: widget.isActive ? 20 : 8,
      height: 8,
      margin: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        color: widget.isActive
            ? widget.color
            : widget.color.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(4),
      ),
      child: isActive
          ? ScaleTransition(
              scale: _pulse,
              child: const SizedBox.expand(),
            )
          : null,
    );
  }
}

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
  late final List<_ConfettiPiece> _pieces = List.generate(40, (i) {
    return _ConfettiPiece(
      color: [
        Color(0xFFD4FF00), // volt
        Color(0xFFD4FF00).withValues(alpha: 0.8),
        const Color(0xFF00E676),
        const Color(0xFF64B5F6),
      ][_random.nextInt(4)],
      startX: _random.nextDouble(),
      rotationSpeed: (_random.nextDouble() - 0.5) * 6,
      fallSpeed: 0.5 + _random.nextDouble() * 0.8,
      drift: (_random.nextDouble() - 0.5) * 0.3,
      size: 6 + _random.nextDouble() * 6,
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