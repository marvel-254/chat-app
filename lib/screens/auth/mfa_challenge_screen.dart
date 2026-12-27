import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../services/supabase.dart';
import '../../services/profile_setup.dart';
import '../../theme/app_colors.dart' as app_colors;
import '../../theme/app_text.dart';
import '../../ui/auth_backdrop.dart';
import '../../ui/errors.dart';
import 'widgets/auth_controls.dart';
import 'widgets/bro_wordmark.dart';

/// Second-factor TOTP verification gate shown when a signed-in session is
/// at AAL1 and the account has a verified TOTP factor (`nextLevel == aal2`).
class MfaChallengeScreen extends StatefulWidget {
  const MfaChallengeScreen({
    super.key,
    this.onVerifyCode,
    this.onVerified,
  });

  /// Optional test hook overriding TOTP challenge+verify.
  final Future<void> Function(String code)? onVerifyCode;

  /// Optional test hook called after successful verification.
  final VoidCallback? onVerified;

  @override
  State<MfaChallengeScreen> createState() => _MfaChallengeScreenState();
}

class _MfaChallengeScreenState extends State<MfaChallengeScreen> {
  final _code = TextEditingController();
  bool _loading = false;
  String? _error;
  String? _codeError;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _codeError = 'Enter the 6-digit code from your app.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _codeError = null;
    });

    try {
      // Re-validate the AAL state at verify time: the session may have
      // changed since the gate decided to route here (refresh, expiry,
      // sign-out, or MFA already completed on another device). Avoids
      // TOCTOU where a stale AAL1 snapshot challenges an already-upgraded
      // or now-different session. Gated on the injected test hook so
      // widget tests can drive verification without a live session.
      if (widget.onVerifyCode == null) {
        final refusal = Supa.authChallengeRefused();
        if (refusal != null) {
          throw StateError(refusal);
        }
      }
      if (widget.onVerifyCode != null) {
        await widget.onVerifyCode!(code);
      } else {
        final factors = await Supa.listMfaFactors();
        final totp = factors.totp.firstOrNull;
        if (totp == null) {
          throw StateError('No active two-factor method was found.');
        }
        await Supa.verifyTotp(factorId: totp.id, code: code);
      }
      if (!mounted) return;
      if (widget.onVerified != null) {
        widget.onVerified!();
      } else {
        final destination = await postAuthDestination('/conversations');
        if (!mounted) return;
        context.go(destination);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = friendlyErrorMessage(
              e,
              fallback:
                  "That 6-digit code didn't match. Check your authenticator app and try again.",
            ));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AuthBackdrop(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const BroWordmark(fontSize: 22),
                    const SizedBox(height: 18),
                    Text(
                      'Two-factor verification',
                      textAlign: TextAlign.center,
                      style: AppText.heroTitleCompact(Theme.of(context)),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Enter the 6-digit code from your authenticator app to continue.',
                      textAlign: TextAlign.center,
                      style: AppText.subtitle(Theme.of(context)),
                    ),
                    const SizedBox(height: 24),
                    if (_error != null) SoftErrorBanner(message: _error!),
                    AuthTextField(
                      controller: _code,
                      label: '6-digit code',
                      prefix: Icons.shield_outlined,
                      placeholder: '123456',
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _verify(),
                      errorText: _codeError,
                      onFocus: () => setState(() => _codeError = null),
                    ),
                    const SizedBox(height: 24),
                    AuthPrimaryButton(
                      key: const Key('mfa-verify-cta'),
                      label: 'Verify',
                      loading: _loading,
                      onPressed: _verify,
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _loading
                          ? null
                          : () async {
                              await Supa.signOut();
                              if (context.mounted) context.go('/login');
                            },
                      child: const Text(
                        'Sign out',
                        style: TextStyle(color: app_colors.P.muted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
