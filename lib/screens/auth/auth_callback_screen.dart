import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../services/supabase.dart';
import '../../services/profile_setup.dart';
import '../../theme/app_colors.dart' as app_colors;
import '../../ui/errors.dart';
import '../../ui/states.dart' show BroSpinner;
import 'widgets/bro_wordmark.dart';

/// Screen that processes authentication callbacks from email links,
/// such as email confirmation or password recovery tokens.
///
/// When a user clicks a button in a confirmation email or password reset
/// email, Supabase redirects to this screen with a token in the URL fragment.
/// This screen processes the token and redirects appropriately.
class AuthCallbackScreen extends StatefulWidget {
  const AuthCallbackScreen({super.key, this.onCallbackComplete, this.onProcessCallback});

  /// Optional test hook called after successful callback processing.
  final VoidCallback? onCallbackComplete;

  /// Optional test hook to override the callback processing logic.
  /// Returns a session directly for testing (null to simulate error).
  final Future<Session?> Function()? onProcessCallback;

  @override
  State<AuthCallbackScreen> createState() => _AuthCallbackScreenState();
}

class _AuthCallbackScreenState extends State<AuthCallbackScreen> {
  bool _processing = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _processCallback();
  }

  Future<void> _processCallback() async {
    try {
      Session? session;

      if (widget.onProcessCallback != null) {
        // Test hook provided - use it
        session = await widget.onProcessCallback!();
      } else {
        // Production: Supabase Flutter SDK automatically processes the token from the URL fragment
        // when getSession() is called. This handles both email confirmation
        // and password recovery tokens.
        session = await Supa.client.auth.getSession();
      }

      if (!mounted) return;

      if (session != null) {
        // Successfully processed - we have a valid session now
        if (widget.onCallbackComplete != null) {
          widget.onCallbackComplete!();
        }
        final destination = await postAuthDestination('/conversations');
        if (!mounted) return;
        context.go(destination);
      } else if (mounted) {
        // No session - the callback processing didn't result in a session
        // This can happen if the token was expired or invalid
        setState(() {
          _processing = false;
          _error = friendlyErrorMessage(
            null,
            fallback:
                "We couldn't confirm your email. The link may have expired.",
          );
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _processing = false;
        _error = friendlyErrorMessage(
          e,
          fallback: "That link doesn't work. Try requesting a new one.",
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        color: Theme.of(context).colorScheme.surface,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const BroWordmark(),
                  const SizedBox(height: 28),
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.25),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
                          blurRadius: 28,
                        ),
                      ],
                    ),
                    child: Center(
                      child: BroSpinner(
                        size: 32,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (_processing)
                    const Text(
                      'Confirming your email...',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: Colors.white70,
                      ),
                    )
                  else if (_error != null)
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(height: 8),
                        SoftErrorBanner(message: _error!),
                        const SizedBox(height: 16),
                        TextButton(
                          onPressed: () => context.go('/login'),
                          child: const Text(
                            'Back to Sign In',
                            style: TextStyle(
                              color: app_colors.P.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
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