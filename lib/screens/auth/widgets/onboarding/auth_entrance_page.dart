import 'package:flutter/material.dart';

import '../../../../theme/app_text.dart';
import '../../../../ui/motion.dart';
import '../../../../ui/onboarding_motion.dart';

/// ============================================================================
/// Final transition into authentication
/// Premium transition showing "Enter BRO" feeling with clear actions
/// ============================================================================
final class AuthEntrancePage extends StatefulWidget {
  const AuthEntrancePage({
    super.key,
    required this.onSignIn,
    required this.onSignUp,
  });

  final VoidCallback onSignIn;
  final VoidCallback onSignUp;

  @override
  State<AuthEntrancePage> createState() => _AuthEntrancePageState();
}

class _AuthEntrancePageState extends State<AuthEntrancePage>
    with TickerProviderStateMixin {
  late final AnimationController _entranceController;
  late final Animation<double> _contentFade;
  late final Animation<Offset> _contentSlide;
  late final Animation<double> _logoScale;
  late final Animation<double> _dividerExpand;

  @override
  void initState() {
    super.initState();
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );

    final curve = Curves.easeOutCubic;

    _contentFade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: Interval(0.0, 0.7, curve: curve),
      ),
    );

    _contentSlide = Tween<Offset>(
      begin: const Offset(0, 0.08),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: Interval(0.0, 0.7, curve: curve),
      ),
    );

    _logoScale = Tween<double>(begin: 0.8, end: 1.0).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: Interval(0.0, 0.6, curve: Curves.easeOutBack),
      ),
    );

    _dividerExpand = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: Interval(0.2, 0.5, curve: Curves.easeOut),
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return CinematicScene(
      child: SafeArea(
        child: AnimatedBuilder(
          animation: _entranceController,
          builder: (context, _) {
            return FadeTransition(
              opacity: _contentFade,
              child: SlideTransition(
                position: _contentSlide,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Column(
                    children: [
                      const Spacer(flex: 3),
                      // Logo/Wordmark
                      ScaleTransition(
                        scale: _logoScale,
                        child: const CinematicWordmark(),
                      ),
                      const SizedBox(height: 24),
                      // Heading
                      Text(
                        'Welcome to BRO.',
                        textAlign: TextAlign.center,
                        style: AppText.heroTitle(theme).copyWith(
                          fontSize: 28,
                          height: 1.05,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Your people. Your space. Your conversations.',
                        textAlign: TextAlign.center,
                        style: AppText.subtitle(theme).copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 32),
                      // Premium divider
                      _buildDivider(theme),
                      const SizedBox(height: 32),
                      // Primary CTA
                      PremiumButton(
                        onPressed: widget.onSignUp,
                        label: 'Create Account',
                        icon: Icons.person_add_rounded,
                      ),
                      const SizedBox(height: 16),
                      // Secondary button
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: OutlinedButton.icon(
                          onPressed: widget.onSignIn,
                          icon: const Icon(Icons.login_rounded, size: 20),
                          label: const Text(
                            'Sign In',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.2,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: theme.colorScheme.primary,
                            side: BorderSide(
                              color: theme.colorScheme.primary,
                              width: 1.5,
                            ),
                            shape: const StadiumBorder(),
                          ),
                        ),
                      ),
                      const Spacer(flex: 4),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildDivider(ThemeData theme) {
    return AnimatedBuilder(
      animation: _dividerExpand,
      builder: (context, child) {
        return Row(
          children: [
            Expanded(
              child: Divider(
                height: 1,
                color: theme.colorScheme.outline.withValues(alpha: 0.3),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                'or continue with',
                style: AppText.oauthDivider(theme).copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Expanded(
              child: Divider(
                height: 1,
                color: theme.colorScheme.outline.withValues(alpha: 0.3),
              ),
            ),
          ],
        );
      },
    );
  }
}