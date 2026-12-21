import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../theme/app_colors.dart' as app_colors;
import '../../services/supabase.dart';
import '../../services/connection_monitor.dart';
import '../../services/hibp_password_check.dart';
import '../../ui/errors.dart';
import '../../ui/motion.dart';
import '../../ui/auth_backdrop.dart';
import '../../theme/app_text.dart';
import '../../app_constants.dart';
import 'auth_validation.dart';
import 'widgets/auth_controls.dart';
import 'widgets/auth_prop_backdrop.dart';
import 'widgets/bro_wordmark.dart';
import 'widgets/password_strength_meter.dart';
import 'widgets/welcome_hero.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    this.onSignIn,
    this.onSignUp,
    this.onLeakedCheck,
  });

  /// Optional test hook overriding `Supa.signIn`.
  final Future<void> Function(String email, String password)? onSignIn;

  /// Optional test hook overriding `Supa.signUp`. Returns true when a session
  /// was created, false when the user must confirm their email first.
  final Future<bool> Function(String email, String password, String username)?
      onSignUp;

  /// Optional test hook overriding `HibpPasswordCheck.isLeaked`.
  final Future<bool> Function(String password)? onLeakedCheck;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _username = TextEditingController();
  bool _isSignUp = false;
  String _guideTarget = 'email';
  bool _loading = false;
  String? _error;
  String? _notice;
  String? _unconfirmedEmail; // email that needs confirmation
  final Map<String, String?> _fieldErrors = {};
  int _failedSignInAttempts = 0;
  int _cooldownSeconds = 0;
  Timer? _cooldownTimer;

  @override
  void initState() {
    super.initState();
    _password.addListener(() {
      if (_isSignUp && mounted) setState(() {});
    });
  }

  void _startCooldown(Duration duration) {
    _cooldownTimer?.cancel();
    if (duration <= Duration.zero) return;
    setState(() => _cooldownSeconds = duration.inSeconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _cooldownSeconds = 0);
      } else {
        setState(() => _cooldownSeconds -= 1);
      }
    });
  }

  void _clearFieldError(String field) {
    setState(() => _fieldErrors.remove(field));
  }

  /// Focuses the first field with an error for accessibility.
  /// Uses a post-frame callback to ensure the field is rendered after
  /// the state update that sets the error text.
  void _focusFirstError() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_fieldErrors['username'] != null) {
        _guideTarget = 'username';
        setState(() {});
      } else if (_fieldErrors['email'] != null) {
        _guideTarget = 'email';
        setState(() {});
      } else if (_fieldErrors['password'] != null) {
        _guideTarget = 'password';
        setState(() {});
      }
    });
  }

  void _switchMode(bool isSignUp) {
    if (_loading) return;
    setState(() {
      _isSignUp = isSignUp;
      _guideTarget = isSignUp ? 'username' : 'email';
      _error = null;
      _notice = null;
      _unconfirmedEmail = null;
      _fieldErrors.clear();
    });
  }

  String? _validateForm({required bool isSignUp}) {
    final errors = <String, String?>{};
    final email = _email.text.trim();
    final password = _password.text;

    if (isSignUp) {
      errors['username'] = validateUsername(_username.text);
      errors['password'] = validatePassword(password);
    } else {
      errors['password'] = validateSignInPassword(password);
    }
    errors['email'] = validateEmail(email);
    errors.removeWhere((_, value) => value == null);

    setState(() {
      _fieldErrors
        ..clear()
        ..addAll(errors);
    });
    if (errors.isNotEmpty) return 'Please fix the highlighted fields.';
    return null;
  }

  Future<void> _submit() async {
    final isSignUp = _isSignUp;
    if (_loading) return;
    if (_cooldownSeconds > 0 && !isSignUp) return;
    setState(() {
      _loading = true;
      _error = null;
      _notice = null;
    });
    try {
      final validation = _validateForm(isSignUp: isSignUp);
      if (validation != null) {
        // Focus the first field with an error for accessibility
        _focusFirstError();
        return; // inline errors already set; no banner needed
      }
      if (!ConnectionMonitor.isOnline.value && widget.onSignIn == null) {
        if (mounted) {
          setState(() =>
              _error = "You're offline. Check your connection and try again.");
        }
        return;
      }
      final email = _email.text.trim();
      final password = _password.text;
      if (isSignUp) {
        final leaked = await (widget.onLeakedCheck ??
            HibpPasswordCheck.isLeaked)(password);
        if (leaked) {
          if (mounted) {
            setState(() {
              _fieldErrors['password'] =
                  'This password has appeared in a known data breach. Please choose a different one.';
            });
          }
          return;
        }
        final sessionCreated = widget.onSignUp != null
            ? await widget.onSignUp!(email, password, _username.text.trim())
            : (await Supa.signUp(
                  email,
                  password,
                  _username.text.trim(),
                ))
                    .session !=
                null;
        // Supabase may require email confirmation before sign-in is allowed.
        // If no session was created, the user must confirm their email first.
        if (!sessionCreated) {
          if (mounted) {
            context.go('/confirm', extra: email);
          }
          return;
        }
      } else if (widget.onSignIn != null) {
        // Custom sign-in hook (tests/pre-auth): the caller owns rate limiting.
        await widget.onSignIn!(email, password);
        _failedSignInAttempts = 0;
        return;
      } else {
        // Server-side rate limit check
        final guard = await Supa.authGuardCheck(email);
        if (!guard['allowed']) {
          final retry = (guard['retry_in_seconds'] as int? ?? 0);
          if (mounted) {
            setState(
                () => _error = 'Too many attempts. Try again in ${retry}s.');
          }
          _startCooldown(Duration(seconds: retry));
          return;
        }
        try {
          await Supa.signIn(email, password);
          _failedSignInAttempts = 0;
          await Supa.authGuardReset(email);
          if (Supa.needsMfaChallenge()) {
            if (mounted) context.go('/mfa-challenge');
            return;
          }
        } catch (e) {
          await Supa.authGuardFail(email);
          rethrow;
        }
      }
      if (mounted) {
        context.go(_redirectDestination(context));
      }
    } catch (e) {
      // Handle special cases that should NOT show a generic error banner
      if (e is AuthApiException && e.code == 'email_not_confirmed') {
        // The account exists but the email hasn't been confirmed yet (#49).
        // Show inline notice with resend button instead of routing away.
        if (mounted) {
          setState(() {
            _unconfirmedEmail = _email.text.trim();
            _notice =
                'This email needs to be confirmed. Check your inbox or resend below.';
          });
        }
        return;
      }
      // Track consecutive sign-in failures and apply the client cooldown.
      if (!isSignUp) {
        _failedSignInAttempts++;
        final cooldown = loginCooldownForFailures(_failedSignInAttempts);
        if (cooldown > Duration.zero) {
          _startCooldown(cooldown);
        }
      }
      // Generic error handling for all other exceptions
      if (mounted) {
        setState(() {
          _error = friendlyErrorMessage(
            e,
            fallback: isSignUp
                ? "We couldn't create your account. Please try again."
                : "We couldn't sign you in. Please try again.",
          );
        });
        // Focus the first field with an error for accessibility
        _focusFirstError();
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _forgotPassword() async {
    final email = _email.text.trim();
    final emailError = validateEmail(email);
    if (emailError != null) {
      setState(() {
        _fieldErrors['email'] = emailError;
        _error = null;
        _notice = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _notice = null;
      _fieldErrors.remove('email');
    });
    try {
      await Supa.resetPasswordForEmail(email);
      if (mounted) {
        setState(() => _notice =
            'If an account exists for $email, a reset link is on the way. Check your inbox.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = friendlyErrorMessage(
              e,
              fallback:
                  "We couldn't send the reset email just now. Please try again.",
            ));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resendConfirmation() async {
    if (_unconfirmedEmail == null) return;
    setState(() {
      _loading = true;
      _error = null;
      _notice = null;
    });
    try {
      await Supa.resendConfirmation(_unconfirmedEmail!);
      if (mounted) {
        setState(() => _notice = 'Confirmation email sent. Check your inbox.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = friendlyErrorMessage(
              e,
              fallback: "Couldn't resend confirmation. Please try again.",
            ));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _email.dispose();
    _password.dispose();
    _username.dispose();
    super.dispose();
  }

  String get _heading =>
      _isSignUp ? 'Your people.\nYour place.' : 'Good to see you, Bro.';

  String get _subheading => _isSignUp
      ? 'Make room for the conversations that matter.'
      : 'All your conversations, right here.';

  Widget _buildCompactHeader() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Enterprise branding: App icon + wordmark
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (MediaQuery.sizeOf(context).width >= 360) ...[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Theme.of(context).colorScheme.primary,
                      Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.85),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [
                    BoxShadow(
                      color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: const Center(
                  child: Text(
                    'B',
                    style: TextStyle(
                      color: Colors.black,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      height: 1,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
            ],
            const BroWordmark(),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          _heading,
          textAlign: TextAlign.center,
          maxLines: 2,
          style: AppText.heroTitleCompact(Theme.of(context)),
        ),
        const SizedBox(height: 6),
        Text(
          _subheading,
          textAlign: TextAlign.center,
          style: AppText.subtitle(Theme.of(context)),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _buildForm(BuildContext context) {
    final isSignIn = !_isSignUp;
    return AutofillGroup(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Segmented Sign In / Create toggle
          AuthModeToggle(
            isSignUp: _isSignUp,
            onChanged: _switchMode,
            enabled: !_loading,
          ),
          const SizedBox(height: 20),

          ValueListenableBuilder<bool>(
            valueListenable: ConnectionMonitor.isOnline,
            builder: (context, online, _) {
              if (online) return const SizedBox.shrink();
              return const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: AuthNoticeBanner(
                    message: "You're offline. Signing in needs a connection."),
              );
            },
          ),
          if (_error != null) AuthErrorSummary(message: _error!),
          if (_notice != null)
            AuthNoticeBanner(
              message: _notice!,
              action: _unconfirmedEmail != null && !_loading
                  ? TextButton(
                      onPressed: _resendConfirmation,
                      child: const Text('Resend'),
                    )
                  : null,
            ),

          // Fields
          if (_isSignUp) ...[
            AuthTextField(
              controller: _username,
              label: 'What They Call You',
              prefix: Icons.badge_outlined,
              suffix: Icons.check_circle,
              suffixColor: app_colors.P.primary,
              placeholder: 'alex_vance',
              textInputAction: TextInputAction.next,
              isGuideTarget: _guideTarget == 'username',
              autofillHints: const [AutofillHints.newUsername],
              autocorrect: false,
              errorText: _fieldErrors['username'],
              onFocus: () {
                _clearFieldError('username');
                setState(() => _guideTarget = 'username');
              },
            ),
            const SizedBox(height: 16),
          ],
          AuthTextField(
            controller: _email,
            label: 'Email',
            prefix: Icons.alternate_email_outlined,
            placeholder: 'you@bro.network',
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            isGuideTarget: _guideTarget == 'email',
            autofillHints: isSignIn
                ? const [AutofillHints.email]
                : const [AutofillHints.newUsername, AutofillHints.email],
            autocorrect: false,
            errorText: _fieldErrors['email'],
            onFocus: () {
              _clearFieldError('email');
              setState(() => _guideTarget = 'email');
            },
          ),
          const SizedBox(height: 16),
          AuthTextField(
            controller: _password,
            label: 'Password',
            prefix: Icons.lock_outline,
            placeholder: '••••••••',
            obscureText: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            isGuideTarget: _guideTarget == 'password',
            autofillHints: isSignIn
                ? const [AutofillHints.password]
                : const [AutofillHints.newPassword],
            errorText: _fieldErrors['password'],
            helperText: _isSignUp
                ? 'At least 8 characters with a lowercase letter, an uppercase letter, and a number.'
                : null,
            onFocus: () {
              _clearFieldError('password');
              setState(() => _guideTarget = 'password');
            },
          ),
          if (_isSignUp) PasswordStrengthMeter(password: _password.text),
          if (isSignIn) ...[
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _loading ? null : _forgotPassword,
                style: TextButton.styleFrom(
                  foregroundColor: app_colors.P.muted,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                ),
                child: Text(
                  'Forgot password?',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ] else
            const SizedBox(height: 24),

          if (_cooldownSeconds > 0 && isSignIn)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'Too many attempts. Try again in ${_cooldownSeconds}s.',
                style: const TextStyle(
                  color: Color(0xFFFF8D8D),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),

          // CTA
          AuthPrimaryButton(
            key: const Key('auth-cta'),
            label: _isSignUp
                ? 'Create Account'
                : (_cooldownSeconds > 0
                    ? 'Wait ${_cooldownSeconds}s'
                    : 'Sign In'),
            loading: _loading,
            onPressed: (_cooldownSeconds > 0 && isSignIn) ? null : _submit,
          ),
          const SizedBox(height: 20),
          _OAuthDivider(color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 14),
          _OAuthButton(
            loading: _loading,
            onPressed: _signInWithGoogle,
            leading: Image.asset(
              'assets/icons/google_g.png',
              width: 20,
              height: 20,
              semanticLabel: 'Google logo',
            ),
            label: 'Continue with Google',
            googleStyle: true,
          ),
          const SizedBox(height: 10),
          _OAuthButton(
            loading: _loading,
            onPressed: _signInWithGitHub,
            leading: _ProviderIcon(
              asset: 'assets/icons/github.png',
              color: Theme.of(context).colorScheme.onSurface,
              semanticLabel: 'GitHub logo',
            ),
            label: 'Continue with GitHub',
          ),
          const SizedBox(height: 14),
          TextButton(
            onPressed: _loading ? null : () => _switchMode(!_isSignUp),
            child: Text.rich(
              TextSpan(
                style: const TextStyle(fontSize: 14, color: app_colors.P.muted),
                children: [
                  TextSpan(
                      text: _isSignUp
                          ? 'Already in the crew? '
                          : 'Need an account? '),
                  TextSpan(
                    text: _isSignUp ? 'Sign in' : 'Create an account',
                    style: const TextStyle(
                      color: app_colors.P.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text('By stepping in, you rep the Bro Code.',
              style: AppText.caption(Theme.of(context))),
          if (buildNumber.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('BRO · build $buildNumber', style: AppText.caption(Theme.of(context))),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final compactHeight = size.height < 700;
    final wide = size.width >= app_colors.desktopBreakpoint;
    final reduce = reduceMotionOf(context);
    final showHero = !keyboardOpen && !compactHeight;

    final form = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: _buildForm(context),
    );

    Widget content;
    if (wide && showHero) {
      // The prop is the page background (see AuthPropBackdrop), so the copy and
      // the form stack in one column on the left and she keeps the right.
      content = Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 11,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                WelcomeHero(
                  isSignUp: _isSignUp,
                  animate: !reduce,
                  showProp: false,
                ),
                const SizedBox(height: 28),
                form,
              ],
            ),
          ),
          const Spacer(flex: 9),
        ],
      );
    } else {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showHero) ...[
            WelcomeHero(
              isSignUp: _isSignUp,
              animate: !reduce,
              showProp: false,
            ),
            const SizedBox(height: 28),
          ] else if (!keyboardOpen) ...[
            _buildCompactHeader(),
          ],
          form,
        ],
      );
    }

    return Scaffold(
      body: AuthBackdrop(
        child: Stack(
          fit: StackFit.expand,
          children: [
            const AuthPropBackdrop(),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding:
                      EdgeInsets.fromLTRB(24, keyboardOpen ? 12 : 20, 24, 24),
                  child: ConstrainedBox(
                    constraints:
                        BoxConstraints(maxWidth: wide && showHero ? 940 : 460),
                    child: content,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _signInWithGoogle() => _runOAuth(
        Supa.signInWithGoogle,
        "Couldn't sign in with Google. Please try again.",
      );

  Future<void> _signInWithGitHub() => _runOAuth(
        Supa.signInWithGitHub,
        "Couldn't sign in with GitHub. Please try again.",
      );

  Future<void> _runOAuth(
    Future<void> Function() action,
    String fallback,
  ) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
      _notice = null;
    });
    try {
      if (!ConnectionMonitor.isOnline.value) {
        if (mounted) {
          setState(
              () => _error = "You're offline. Signing in needs a connection.");
        }
        return;
      }
      await action();
    } catch (e) {
      if (mounted) {
        setState(() => _error = friendlyErrorMessage(e, fallback: fallback));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _redirectDestination(BuildContext context) {
    final redirect = GoRouterState.of(context).uri.queryParameters['redirect'];
    if (redirect != null &&
        redirect.startsWith('/') &&
        !redirect.startsWith('//')) {
      return redirect;
    }
    return '/conversations';
  }
}

class _OAuthButton extends StatelessWidget {
  const _OAuthButton({
    required this.leading,
    required this.label,
    required this.loading,
    required this.onPressed,
    this.googleStyle = false,
  });

  final Widget leading;
  final String label;
  final bool loading;
  final VoidCallback onPressed;
  final bool googleStyle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    // Google brand: white bg, dark text, grey border on light; dark bg, light text, grey border on dark
    final bgColor = googleStyle ? (isDark ? const Color(0xFF202124) : Colors.white) : theme.colorScheme.surface;
    final borderColor = googleStyle ? const Color(0xFFDADCE0) : theme.colorScheme.outline;
    final fgColor = googleStyle ? (isDark ? Colors.white : const Color(0xFF3C4043)) : theme.colorScheme.onSurface;
    return Semantics(
      button: true,
      label: label,
      enabled: !loading,
      child: Material(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: loading ? null : onPressed,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              border: Border.all(
                color: loading
                    ? theme.colorScheme.outline.withValues(alpha: 0.5)
                    : borderColor,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                if (loading)
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: theme.colorScheme.primary,
                    ),
                  )
                else
                  leading,
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.oauthButton(Theme.of(context)).copyWith(
                      color: loading
                          ? theme.colorScheme.onSurfaceVariant
                          : fgColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProviderIcon extends StatelessWidget {
  const _ProviderIcon({
    required this.asset,
    required this.color,
    this.semanticLabel,
  });

  final String asset;
  final Color color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => ColorFiltered(
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
        child: Semantics(
          label: semanticLabel ?? 'Provider icon',
          child: Image.asset(asset, width: 20, height: 20),
        ),
      );
}

class _OAuthDivider extends StatelessWidget {
  const _OAuthDivider({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(child: Divider(color: color.withValues(alpha: 0.45))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              'or continue with',
              style: AppText.oauthDivider(Theme.of(context)).copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(child: Divider(color: color.withValues(alpha: 0.45))),
        ],
      );
}
