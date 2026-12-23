import 'package:flutter/material.dart';

import '../../../theme/app_text.dart';
import '../../../ui/motion.dart';
import '../widgets/bro_wordmark.dart';
import 'onboarding_chrome.dart';

/// Hand-off moment after setup: a calm, single-focus prompt to create an
/// account or sign in. Dark/light aware and scroll-safe.
final class OnboardingAuthPrompt extends StatefulWidget {
  const OnboardingAuthPrompt({
    super.key,
    required this.onSignIn,
    required this.onSignUp,
  });

  final VoidCallback onSignIn;
  final VoidCallback onSignUp;

  @override
  State<OnboardingAuthPrompt> createState() => _OnboardingAuthPromptState();
}

class _OnboardingAuthPromptState extends State<OnboardingAuthPrompt>
    with SingleTickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: OnboardingMotion.reveal,
  );

  bool _motionSynced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_motionSynced) return;
    _motionSynced = true;
    if (reduceMotionOf(context)) {
      _intro.value = 1;
    } else {
      _intro.forward();
    }
  }

  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduce = reduceMotionOf(context);

    Widget reveal({required int slot, required Widget child}) {
      if (reduce) return child;
      final start = (slot * 0.12).clamp(0.0, 0.6);
      final curve = CurvedAnimation(
        parent: _intro,
        curve: Interval(start, (start + 0.5).clamp(0.0, 1.0),
            curve: Curves.easeOutCubic),
      );
      return FadeTransition(
        opacity: curve,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.06),
            end: Offset.zero,
          ).animate(curve),
          child: child,
        ),
      );
    }

    return OnboardingCanvas(
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  reveal(slot: 0, child: const BroWordmark(fontSize: 16)),
                  const SizedBox(height: 28),
                  reveal(
                    slot: 1,
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: theme.colorScheme.primary
                              .withValues(alpha: 0.35),
                        ),
                      ),
                      child: Icon(
                        Icons.done_all_rounded,
                        size: 28,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  reveal(
                    slot: 2,
                    child: Text(
                      'Ready when you are.',
                      textAlign: TextAlign.center,
                      style: AppText.displayLG(theme).copyWith(
                        fontSize: 32,
                        height: 1.08,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  reveal(
                    slot: 3,
                    child: Text(
                      'Create an account or sign in. Everything you picked will be waiting for you.',
                      textAlign: TextAlign.center,
                      style: AppText.body(theme).copyWith(
                        fontSize: 15,
                        height: 1.5,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(height: 34),
                  reveal(
                    slot: 4,
                    child: Column(
                      children: [
                        OnboardingPrimaryButton(
                          label: 'Create account',
                          icon: Icons.arrow_forward_rounded,
                          onPressed: widget.onSignUp,
                        ),
                        const SizedBox(height: 12),
                        OnboardingPrimaryButton(
                          label: 'Sign in',
                          primary: false,
                          onPressed: widget.onSignIn,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  reveal(
                    slot: 5,
                    child: Text(
                      'Free to use · No ads · No tracking',
                      textAlign: TextAlign.center,
                      style: AppText.caption(theme).copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
