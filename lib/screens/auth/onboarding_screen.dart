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

/// Multi-page onboarding with smooth page transitions and staggered entrance animations.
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
      // Small delay to let PageView settle, then jump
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
      if (_surveySelections.isNotEmpty) {
        await OnboardingFlags.setSurveySelections(_surveySelections.toList());
      }
      await markOnboardingComplete();
    } catch (e) {
      // Persistence failed - surface error and DON'T navigate to avoid redirect loops.
      // User can retry after seeing the error.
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
    // Confetti burst on completion (respects reduce-motion)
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

  void _openDemo() {
    if (_currentPage == 0) {
      OnboardingAnalytics.logEvent(
        OnboardingAnalytics.eventTryDemo,
        params: {'page': 0, 'demo': 'circles'},
      );
      _showCircleBuilderDemo();
    } else if (_currentPage == 1) {
      OnboardingAnalytics.logEvent(
        OnboardingAnalytics.eventTryDemo,
        params: {'page': 1, 'demo': 'music_share'},
      );
      _showMusicShareDemo();
    }
  }

  void _showCircleBuilderDemo() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _CircleBuilderDemo(),
    );
  }

  void _showMusicShareDemo() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _MusicShareDemo(),
    );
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
                    _Carousel3DCard(
                      pageIndex: 0,
                      pagePosition: _pagePosition,
                      onTap: () => _jumpOrAnimateTo(0, reduce),
                      child: _OnboardingPage(
                        title: 'Private chat for your\ninner circle.',
                        subtitle:
                            'No ads. No algorithms. Just the people who feel like home.',
                        artwork: _PropArtwork(
                          asset: AuthArt.chat,
                          aspectRatio: AuthArt.chatAspect,
                          height: 214,
                          pageIndex: 0,
                          pagePosition: _pagePosition,
                        ),
                      ),
                    ),
                    _Carousel3DCard(
                      pageIndex: 1,
                      pagePosition: _pagePosition,
                      onTap: () => _jumpOrAnimateTo(1, reduce),
                      child: _OnboardingPage(
                        title: 'Create circles for\nfamily, squad, work.',
                        subtitle:
                            'Each with its own vibe. Drag to reorder. Long-press for options.',
                        artwork: _PropArtwork(
                          asset: AuthArt.circle,
                          aspectRatio: AuthArt.circleAspect,
                          height: 232,
                          pageIndex: 1,
                          pagePosition: _pagePosition,
                        ),
                      ),
                    ),
                    _Carousel3DCard(
                      pageIndex: 2,
                      pagePosition: _pagePosition,
                      onTap: () => _jumpOrAnimateTo(2, reduce),
                      child: _OnboardingPage(
                        title: 'Share tracks, voice notes,\nreplies — instant.',
                        subtitle:
                            'Even offline. Music, messages, moments. All in one thread.',
                        artwork: _PropArtwork(
                          asset: AuthArt.bolt,
                          aspectRatio: AuthArt.boltAspect,
                          height: 244,
                          shadow: false,
                          pageIndex: 2,
                          pagePosition: _pagePosition,
                        ),
                      ),
                    ),
                    _Carousel3DCard(
                      pageIndex: 3,
                      pagePosition: _pagePosition,
                      onTap: () => _jumpOrAnimateTo(3, reduce),
                      child: _OnboardingSurveyPage(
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
              // Bottom controls overlay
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
                        // Page indicators (accessible buttons, 44px targets)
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
                                  hoverColor: Theme.of(context).colorScheme.primary
                                      .withValues(alpha: 0.08),
                                  focusColor: Theme.of(context).colorScheme.primary
                                      .withValues(alpha: 0.15),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 18, horizontal: 8),
                                    child: _PageIndicatorDot(
                                      isActive: _currentPage == i,
                                      color: Theme.of(context).colorScheme.primary,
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
                                          backgroundColor:
                                              Theme.of(context).colorScheme.primary,
                                          foregroundColor:
                                              Theme.of(context).colorScheme.onPrimary,
                                          disabledBackgroundColor:
                                              Theme.of(context).colorScheme.primary
                                                  .withValues(alpha: 0.7),
                                          shape: const StadiumBorder(),
                                          elevation: 0,
                                          animationDuration:
                                              const Duration(
                                                  milliseconds: 200),
                                        ),
                                        child: _continuing
                                            ? SizedBox(
                                                width: 21,
                                                height: 21,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2.3,
                                                      color:
                                                          app_colors.P
                                                              .darkOnAccent,
                                                    ),
                                              )
                                            : Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  Text(
                                                    switch (_currentPage) {
                                                      0 => 'Show me circles',
                                                      1 => 'Show me music',
                                                      2 => 'Personalize',
                                                      _ => "Let's go",
                                                    },
                                                    style: AppText.button,
                                                  ),
                                                  SizedBox(width: 9),
                                                  Icon(
                                                    switch (_currentPage) {
                                                      0 =>
                                                          Icons.group_add_rounded,
                                                      1 =>
                                                          Icons.music_note_rounded,
                                                      2 => Icons.tune_rounded,
                                                      _ =>
                                                          Icons.rocket_launch_rounded,
                                                    },
                                                    size: 20,
                                                  ),
                                                ],
                                              ),
                                      ),
                                    ),
                                    if (_currentPage == 0) ...[
                                      SizedBox(height: 10),
                                      SizedBox(
                                        width: double.infinity,
                                        height: 48,
                                        child: OutlinedButton.icon(
                                          onPressed:
                                              () => goToSignUp(context),
                                          icon: const Icon(
                                              Icons.person_add_rounded,
                                              size: 18),
                                          label: Text(
                                            'Create account',
                                            style:
                                                AppText.button.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor:
                                                Theme.of(context).colorScheme.primary,
                                            side: BorderSide(
                                              color: Theme.of(context).colorScheme.primary,
                                              width: 1.5,
                                            ),
                                            shape: const StadiumBorder(),
                                          ),
                                        ),
                                      ),
                                      SizedBox(height: 8),
                                      SizedBox(
                                        width: double.infinity,
                                        height: 48,
                                        child: OutlinedButton.icon(
                                          onPressed:
                                              () => goToSignIn(context),
                                          icon: const Icon(
                                              Icons.login_rounded,
                                              size: 18),
                                          label: Text(
                                            'Sign in',
                                            style:
                                                AppText.button.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor:
                                                Theme.of(context).colorScheme.primary,
                                            side: BorderSide(
                                              color: Theme.of(context).colorScheme.primary,
                                              width: 1.5,
                                            ),
                                            shape: const StadiumBorder(),
                                          ),
                                        ),
                                      ),
                                    ],
                                    if (_currentPage < 2) ...[
                                      SizedBox(height: 10),
                                      SizedBox(
                                        width: double.infinity,
                                        height: 48,
                                        child: OutlinedButton.icon(
                                          onPressed: _openDemo,
                                          icon: Icon(
                                            _currentPage == 0
                                                ? Icons.group_add_rounded
                                                : Icons.music_note_rounded,
                                            size: 18,
                                          ),
                                          label: Text(
                                            _currentPage == 0
                                                ? 'Try circles demo'
                                                : 'Try music share demo',
                                            style: AppText.button.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor:
                                                Theme.of(context).colorScheme.primary,
                                            side: BorderSide(
                                              color: Theme.of(context).colorScheme.primary,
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
                                        padding:
                                            const EdgeInsets.all(12),
                                        margin:
                                            const EdgeInsets.only(bottom: 10),
                                        decoration: BoxDecoration(
                                          color: Theme.of(context).colorScheme.error
                                              .withValues(alpha: 0.10),
                                          border: Border.all(
                                              color: Theme.of(context).colorScheme.error
                                                  .withValues(alpha: 0.35)),
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Icon(Icons.error_outline,
                                                color: Theme.of(context).colorScheme.error,
                                                size: 20),
                                            SizedBox(width: 10),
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
                                    SizedBox(height: 10),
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
              // Top wordmark overlay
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
                        PressScale(
                          onTap: _continue,
                          child: TextButton.icon(
                            onPressed: _continue,
                            icon: const Icon(Icons.skip_next_rounded, size: 18),
                            label: const Text('Skip to sign in'),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 18, vertical: 12),
                              foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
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
}

/// A single onboarding page with staggered entrance animations.
class _OnboardingPage extends StatefulWidget {
  const _OnboardingPage({
    required this.title,
    required this.subtitle,
    required this.artwork,
  });

  final String title;
  final String subtitle;
  final Widget artwork;

  @override
  State<_OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<_OnboardingPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeTitle;
  late final Animation<double> _fadeSubtitle;
  late final Animation<double> _fadeArtwork;
  late final Animation<double> _slideTitle;
  late final Animation<double> _slideSubtitle;
  late final Animation<double> _slideArtwork;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );

    // Staggered entrance: title → subtitle → artwork
    _fadeTitle = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _controller, curve: const Interval(0.0, 0.3)),
    );
    _slideTitle = Tween<double>(begin: 30, end: 0).animate(
      CurvedAnimation(parent: _controller, curve: const Interval(0.0, 0.3)),
    );

    _fadeSubtitle = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _controller, curve: const Interval(0.15, 0.45)),
    );
    _slideSubtitle = Tween<double>(begin: 25, end: 0).animate(
      CurvedAnimation(parent: _controller, curve: const Interval(0.15, 0.45)),
    );

    _fadeArtwork = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _controller, curve: const Interval(0.3, 0.65)),
    );
    _slideArtwork = Tween<double>(begin: 40, end: 0).animate(
      CurvedAnimation(parent: _controller, curve: const Interval(0.3, 0.65)),
    );

    // resolved in didChangeDependencies where MediaQuery is available
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotionOf(context)) {
      _controller.value = 1;
    } else if (!_controller.isAnimating && _controller.value == 0) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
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
                  // Title with fade + slide
                  AnimatedBuilder(
                    animation: _controller,
                    builder: (context, child) {
                      return Opacity(
                        opacity: _fadeTitle.value,
                        child: Transform.translate(
                          offset: Offset(0, _slideTitle.value),
                          child: Text(
                            widget.title,
                            style:
                                compact ? AppText.displayLG : AppText.displayXL,
                          ),
                        ),
                      );
                    },
                  ),
                  SizedBox(height: 13),
                  // Subtitle with fade + slide
                  AnimatedBuilder(
                    animation: _controller,
                    builder: (context, child) {
                      return Opacity(
                        opacity: _fadeSubtitle.value,
                        child: Transform.translate(
                          offset: Offset(0, _slideSubtitle.value),
                          child: Text(
                            widget.subtitle,
                            style: AppText.body,
                          ),
                        ),
                      );
                    },
                  ),
                  SizedBox(height: compact ? 16 : 28),
                  // Artwork with fade + slide
                  AnimatedBuilder(
                    animation: _controller,
                    builder: (context, child) {
                      return Opacity(
                        opacity: _fadeArtwork.value,
                        child: Transform.translate(
                          offset: Offset(0, _slideArtwork.value),
                          child: widget.artwork,
                        ),
                      );
                    },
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

/// The artwork slot for one onboarding page: a single 3D prop, centred.
class _PropArtwork extends StatelessWidget {
  const _PropArtwork({
    required this.asset,
    required this.aspectRatio,
    required this.height,
    this.shadow = true,
    this.pageIndex = 0,
    this.pagePosition,
  });

  final String asset;
  final double aspectRatio;
  final double height;
  final bool shadow;
  final int pageIndex;
  final ValueNotifier<double>? pagePosition;

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotionOf(context);
    return SizedBox(
      height: 278,
      width: double.infinity,
      child: Center(
        child: ValueListenableBuilder<double>(
          valueListenable: pagePosition ?? ValueNotifier(0.0),
          builder: (context, position, _) {
            if (reduce) return _buildProp(context);
            // Scroll parallax: prop lags behind page by a fraction
            final delta = (position - pageIndex).clamp(-1.0, 1.0);
            final parallaxX = delta * 30; // pixels of horizontal lag
            return Transform.translate(
              offset: Offset(parallaxX, 0),
              child: _buildProp(context),
            );
          },
          child: _buildProp(context), // placeholder for type
        ),
      ),
    );
  }

  Widget _buildProp(BuildContext context) {
    return AuthProp(
      asset: asset,
      height: height,
      aspectRatio: aspectRatio,
      shadow: shadow,
      floatAmplitude: 5,
      parallax: 12,
    );
  }
}

/// Animated page indicator dot — pulses when active.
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
      .animate(
          CurvedAnimation(parent: _controller, curve: Curves.easeInOutSine));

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
    final reduce = reduceMotionOf(context);
    final isActive = widget.isActive && !reduce;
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
  late final List<_ConfettiPiece> _pieces = List.generate(40, (i) {
    return _ConfettiPiece(
      color: [
        Theme.of(context).colorScheme.primary,
        Theme.of(context).colorScheme.primary.withValues(alpha: 0.8),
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
  final double startX; // 0..1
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

/// Interactive circle builder demo for onboarding page 2.
class _CircleBuilderDemo extends StatefulWidget {
  const _CircleBuilderDemo();

  @override
  State<_CircleBuilderDemo> createState() => _CircleBuilderDemoState();
}

class _CircleBuilderDemoState extends State<_CircleBuilderDemo> {
  final List<_DemoMember> _members = [
    _DemoMember(
      name: 'You',
      isCurrentUser: true,
      avatarColor: const Color(0xFFD4FF00), // volt - default, will be overridden in initState
    ),
  ];
  final TextEditingController _nameController = TextEditingController();
  static const _maxMembers = 6;
  late final List<Color> _avatarColors;

  @override
  void initState() {
    super.initState();
    _avatarColors = [
      Theme.of(context).colorScheme.primary,
      const Color(0xFF00E676),
      const Color(0xFF64B5F6),
      const Color(0xFFFFB74D),
      const Color(0xFFE57373),
      const Color(0xFFBA68C8),
    ];
    _members[0] = _DemoMember(
      name: 'You',
      isCurrentUser: true,
      avatarColor: Theme.of(context).colorScheme.primary,
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _addMember() {
    final name = _nameController.text.trim();
    if (name.isEmpty || _members.length >= _maxMembers) return;
    setState(() {
      _members.add(_DemoMember(
        name: name,
        isCurrentUser: false,
        avatarColor: _avatarColors[_members.length % _avatarColors.length],
      ));
      _nameController.clear();
    });
  }

  void _removeMember(int index) {
    if (index == 0) return; // Can't remove "You"
    setState(() => _members.removeAt(index));
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 16,
          bottom: MediaQuery.of(context).viewInsets.bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Try Circles',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded,
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            SizedBox(height: 8),
            Text(
              'Add people to your circle. Drag to reorder (in the app).',
              style: AppText.body.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            SizedBox(height: 20),
            // Member avatars
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: List.generate(_members.length, (i) {
                final member = _members[i];
                return _DemoAvatar(
                  member: member,
                  onRemove: i > 0 ? () => _removeMember(i) : null,
                );
              }),
            ),
            SizedBox(height: 20),
            // Add member input
            if (_members.length < _maxMembers)
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _nameController,
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                      decoration: InputDecoration(
                        hintText: 'Add a name...',
                        hintStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        filled: true,
                        fillColor: Theme.of(context).colorScheme.surface,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide:
                              BorderSide(color: Theme.of(context).colorScheme.primary, width: 2),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                      ),
                      onSubmitted: (_) => _addMember(),
                    ),
                  ),
                  SizedBox(width: 12),
                  FilledButton.icon(
                    onPressed: _addMember,
                    icon: const Icon(Icons.add_rounded, size: 20),
                    label: const Text('Add'),
                    style: FilledButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      foregroundColor: Theme.of(context).colorScheme.onPrimary,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 14),
                      shape: const StadiumBorder(),
                    ),
                  ),
                ],
              ),
            SizedBox(height: 16),
            // Preview of the circle card
            if (_members.length > 1) ...[
              Divider(color: Theme.of(context).colorScheme.outline),
              SizedBox(height: 12),
              Text(
                'Circle Preview',
                style: AppText.body.copyWith(
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              SizedBox(height: 12),
              _CircleCardPreview(members: _members),
            ],
          ],
        ),
      ),
    );
  }
}

class _DemoMember {
  const _DemoMember({
    required this.name,
    required this.isCurrentUser,
    required this.avatarColor,
  });
  final String name;
  final bool isCurrentUser;
  final Color avatarColor;
}

class _DemoAvatar extends StatelessWidget {
  const _DemoAvatar({
    required this.member,
    this.onRemove,
  });

  final _DemoMember member;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: member.isCurrentUser
                  ? Theme.of(context).colorScheme.primary
                  : Colors.transparent,
              width: 2,
            ),
          ),
          child: CircleAvatar(
            radius: 36,
            backgroundColor: member.avatarColor.withValues(alpha: 0.2),
            child: Text(
              member.name.isNotEmpty ? member.name[0].toUpperCase() : '?',
              style: TextStyle(
                color: member.avatarColor,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        if (onRemove != null)
          Positioned(
            right: -4,
            top: -4,
            child: GestureDetector(
              onTap: onRemove,
              child: Container(
                width: 20,
                height: 20,
                decoration: const BoxDecoration(
                  color: Colors.redAccent,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.close_rounded,
                    size: 12, color: Colors.white),
              ),
            ),
          ),
        if (member.isCurrentUser)
          Positioned(
            bottom: -4,
            right: -4,
            child: Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                shape: BoxShape.circle,
                border: Border.all(color: Theme.of(context).colorScheme.surface, width: 2),
              ),
              child: const Icon(Icons.check_rounded,
                  size: 12, color: Colors.white),
            ),
          ),
      ],
    );
  }
}

class _CircleCardPreview extends StatelessWidget {
  const _CircleCardPreview({required this.members});

  final List<_DemoMember> members;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
      child: Row(
        children: [
          // Stacked avatars
          Stack(
            children: List.generate(
              members.length.clamp(0, 4),
              (i) => Positioned(
                left: i * 24.0,
                child: CircleAvatar(
                  radius: 20,
                  backgroundColor:
                      members[i].avatarColor.withValues(alpha: 0.2),
                  child: Text(
                    members[i].name[0].toUpperCase(),
                    style: TextStyle(
                      color: members[i].avatarColor,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'My Circle',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  '${members.length} member${members.length == 1 ? '' : 's'}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

/// Music share demo for onboarding page 3.
class _MusicShareDemo extends StatefulWidget {
  const _MusicShareDemo();

  @override
  State<_MusicShareDemo> createState() => _MusicShareDemoState();
}

class _MusicShareDemoState extends State<_MusicShareDemo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );
  late final Animation<double> _slideAnimation =
      Tween<double>(begin: 1.0, end: 0.0).animate(
          CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
  late final Animation<double> _fadeAnimation =
      Tween<double>(begin: 0.0, end: 1.0).animate(CurvedAnimation(
          parent: _controller, curve: const Interval(0.2, 1.0)));

  bool _showShareSheet = false;
  int _selectedCircle = 0;

  static final _demoTrack = _DemoTrack(
    title: 'Late Night Drive',
    artist: 'Synthwave Collective',
    artworkUrl: 'https://picsum.photos/seed/bro-music/300/300.jpg',
    duration: 234,
  );

  static final _demoCircles = [
    _DemoCircle(name: 'Family', memberCount: 4, color: Color(0xFF64B5F6)),
    _DemoCircle(name: 'Squad', memberCount: 6, color: Color(0xFF00E676)),
    _DemoCircle(name: 'Work', memberCount: 8, color: Color(0xFFFFB74D)),
  ];

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _showShareSheet = true);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Stack(
        children: [
          // Background track card
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Try Music Share',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded,
                          color: Theme.of(context).colorScheme.onSurfaceVariant),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                SizedBox(height: 16),
                _TrackCard(
                    track: _demoTrack,
                    onTap: () {
                      setState(() => _showShareSheet = true);
                      _controller.forward(from: 0);
                    }),
              ],
            ),
          ),
          // Share sheet overlay
          if (_showShareSheet)
            AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                return Positioned.fill(
                  child: Material(
                    color: Colors.black
                        .withValues(alpha: 0.4 * _fadeAnimation.value),
                    child: GestureDetector(
                      onTap: () {
                        _controller.reverse().then((_) {
                          if (mounted) setState(() => _showShareSheet = false);
                        });
                      },
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Transform.translate(
                          offset: Offset(0, _slideAnimation.value * 400),
                          child: _ShareSheetContent(
                            track: _demoTrack,
                            circles: _demoCircles,
                            selectedCircle: _selectedCircle,
                            onCircleChanged: (i) =>
                                setState(() => _selectedCircle = i),
                            onShare: () {
                              _controller.reverse().then((_) {
                                if (mounted) {
                                  setState(() => _showShareSheet = false);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                          'Shared to ${_demoCircles[_selectedCircle].name}!'),
                                      backgroundColor: Theme.of(context).colorScheme.primary,
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                }
                              });
                            },
                            onClose: () {
                              _controller.reverse().then((_) {
                                if (mounted) {
                                  setState(() => _showShareSheet = false);
                                }
                              });
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _DemoTrack {
  const _DemoTrack({
    required this.title,
    required this.artist,
    required this.artworkUrl,
    required this.duration,
  });
  final String title;
  final String artist;
  final String artworkUrl;
  final int duration;
}

class _DemoCircle {
  const _DemoCircle({
    required this.name,
    required this.memberCount,
    required this.color,
  });
  final String name;
  final int memberCount;
  final Color color;
}

class _TrackCard extends StatelessWidget {
  const _TrackCard({
    required this.track,
    required this.onTap,
  });

  final _DemoTrack track;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Theme.of(context).colorScheme.outline),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.network(
                track.artworkUrl,
                width: 64,
                height: 64,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  width: 64,
                  height: 64,
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child:
                      Icon(Icons.music_note, color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
            ),
            SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  SizedBox(height: 4),
                  Text(
                    track.artist,
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
                  ),
                  SizedBox(height: 2),
                  Text(
                    '${track.duration ~/ 60}:${(track.duration % 60).toString().padLeft(2, '0')}',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.ios_share_rounded,
              color: Theme.of(context).colorScheme.primary,
              size: 24,
            ),
          ],
        ),
      ),
    );
  }
}

class _ShareSheetContent extends StatelessWidget {
  const _ShareSheetContent({
    required this.track,
    required this.circles,
    required this.selectedCircle,
    required this.onCircleChanged,
    required this.onShare,
    required this.onClose,
  });

  final _DemoTrack track;
  final List<_DemoCircle> circles;
  final int selectedCircle;
  final ValueChanged<int> onCircleChanged;
  final VoidCallback onShare;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle bar
          Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.outline,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          // Track info
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(
                    track.artworkUrl,
                    width: 56,
                    height: 56,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      width: 56,
                      height: 56,
                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                      child: Icon(Icons.music_note,
                          color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Share to circle',
                        style:
                            TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
                      ),
                      Text(
                        track.title,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        track.artist,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded,
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                  onPressed: onClose,
                ),
              ],
            ),
          ),
          Divider(height: 1, color: Theme.of(context).colorScheme.outline),
          // Circle selection
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    'Choose a circle',
                    style: AppText.body.copyWith(
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
                SizedBox(height: 12),
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: circles.length,
                  separatorBuilder: (_, __) => Divider(
                    height: 1,
                    color: Theme.of(context).colorScheme.outline,
                    indent: 64,
                    endIndent: 20,
                  ),
                  itemBuilder: (context, i) {
                    final circle = circles[i];
                    final isSelected = i == selectedCircle;
                    return InkWell(
                      onTap: () => onCircleChanged(i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 14),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: circle.color.withValues(alpha: 0.15),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.group_rounded,
                                color: circle.color,
                                size: 22,
                              ),
                            ),
                            SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    circle.name,
                                    style: TextStyle(
                                      color: Theme.of(context).colorScheme.onSurface,
                                      fontSize: 16,
                                      fontWeight: isSelected
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                    ),
                                  ),
                                  Text(
                                    '${circle.memberCount} members',
                                    style: TextStyle(
                                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                                        fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            if (isSelected)
                              Icon(
                                Icons.check_circle_rounded,
                                color: Theme.of(context).colorScheme.primary,
                                size: 24,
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
          Divider(height: 1, color: Theme.of(context).colorScheme.outline),
          // Share button
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: FilledButton.icon(
              onPressed: onShare,
              icon: const Icon(Icons.send_rounded, size: 20),
              label: const Text('Share Track'),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
                minimumSize: const Size(double.infinity, 52),
                shape: const StadiumBorder(),
                textStyle: AppText.button,
              ),
            ),
          ),
        ],
      ),
    );
  }
}


class _Carousel3DCard extends StatelessWidget {
  const _Carousel3DCard({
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
            ..setEntry(3, 2, 0.0012)
            ..rotateY(delta * 0.42);
        }

        final scale = reduce ? 1.0 : (1.0 - absDelta * 0.14).clamp(0.82, 1.0);
        final opacity = reduce ? 1.0 : (1.0 - absDelta * 0.35).clamp(0.45, 1.0);
        final translateY = reduce ? 0.0 : absDelta * 14.0;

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
                      color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.primary.withValues(
                          alpha: isActive ? 0.28 : 0.08,
                        ),
                        width: isActive ? 1.5 : 1.0,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: isActive ? 0.35 : 0.15,
                          ),
                          blurRadius: isActive ? 32 : 14,
                          offset: Offset(0, isActive ? 16 : 8),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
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

class _OnboardingSurveyPage extends StatelessWidget {
  const _OnboardingSurveyPage({
    required this.selections,
    required this.onToggle,
  });

  final Set<String> selections;
  final ValueChanged<String> onToggle;

  static const _options = [
    (
      id: 'family',
      label: 'Family & Close Friends',
      subtitle: 'Private group chats & daily check-ins',
      icon: Icons.favorite_rounded,
    ),
    (
      id: 'squad',
      label: 'Squad & Gaming',
      subtitle: 'Voice drops, clips, and late-night hangs',
      icon: Icons.sports_esports_rounded,
    ),
    (
      id: 'work',
      label: 'Work & Projects',
      subtitle: 'Focused circles without the noise',
      icon: Icons.work_rounded,
    ),
    (
      id: 'music',
      label: 'Music & Hangouts',
      subtitle: 'Share tracks and listen together',
      icon: Icons.headphones_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 620;
        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            20,
            compact ? 24 : 40,
            20,
            compact ? 120 : 148,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'QUICK SETUP',
                      style: AppText.caption.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ),
                  SizedBox(height: 14),
                  Text(
                    'Tailor your space.',
                    textAlign: TextAlign.center,
                    style: compact ? AppText.displayLG : AppText.displayXL,
                  ),
                  SizedBox(height: 10),
                  Text(
                    'Pick what matters most so we can set up your first circles.',
                    textAlign: TextAlign.center,
                    style: AppText.body.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  SizedBox(height: 22),
                  ..._options.map((opt) {
                    final selected = selections.contains(opt.id);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: InkWell(
                        onTap: () => onToggle(opt.id),
                        borderRadius: BorderRadius.circular(16),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.14)
                                : Theme.of(context).colorScheme.surface.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: selected
                                  ? Theme.of(context).colorScheme.primary
                                  : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.16),
                              width: selected ? 1.5 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: selected
                                      ? Theme.of(context).colorScheme.primary
                                      : Theme.of(context).colorScheme.surface,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  opt.icon,
                                  size: 20,
                                  color: selected
                                      ? Theme.of(context).colorScheme.onPrimary
                                      : Theme.of(context).colorScheme.onSurface,
                                ),
                              ),
                              SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      opt.label,
                                      style: AppText.body.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: Theme.of(context).colorScheme.onSurface,
                                      ),
                                    ),
                                    Text(
                                      opt.subtitle,
                                      style: AppText.caption.copyWith(
                                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                selected
                                    ? Icons.check_circle_rounded
                                    : Icons.radio_button_unchecked_rounded,
                                color: selected
                                    ? Theme.of(context).colorScheme.primary
                                    : Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                                size: 22,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
