import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart' hide Presence;
import '../../theme/app_colors.dart' as app_colors;
import '../../services/core/supabase.dart';
import '../../services/profile/linked_devices.dart';
import '../../ui/errors.dart';
import '../../ui/states.dart';
import 'login_screen.dart';
import 'widgets/bro_wordmark.dart';

/// Callback type for restarting the app (set by main.dart to avoid circular imports).
RestartAppCallback? restartAppCallback;

typedef RestartAppCallback = void Function();

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});
  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: Supa.authStateChanges,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BroWordmark(fontSize: 22),
                  SizedBox(height: 18),
                  BroSpinner(size: 22),
                ],
              ),
            ),
          );
        }
        if (snapshot.hasError) {
          return _AuthErrorState(error: friendlyErrorMessage(snapshot.error));
        }
        final event = snapshot.data?.event;
        if (event == AuthChangeEvent.passwordRecovery ||
            Supa.passwordRecoveryPending.value) {
          Supa.passwordRecoveryPending.value = true;
          return const _RedirectPlaceholder(route: '/reset-password');
        }
        final session = snapshot.data?.session;
        if (session != null) {
          if (Supa.needsMfaChallenge()) {
            return const _RedirectPlaceholder(route: '/mfa-challenge');
          }
          // Ensure last_seen is recorded on cold start
          unawaited(Supa.recordLastSeen());
          unawaited(LinkedDevices.registerCurrentDeviceSilently());
          // Navigate to conversations; the router will handle the redirect.
          return const _RedirectPlaceholder(route: '/conversations');
        }
        return const LoginScreen();
      },
    );
  }
}

/// Placeholder that navigates to [route] when auth state settles.
class _RedirectPlaceholder extends StatelessWidget {
  const _RedirectPlaceholder({required this.route});
  final String route;

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) context.go(route);
    });
    return const Scaffold();
  }
}

class _AuthErrorState extends StatelessWidget {
  const _AuthErrorState({required this.error});
  final String error;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_outlined,
                  color: app_colors.P.muted, size: 48),
              const SizedBox(height: 16),
              Text("We can't reach BRO right now",
                  style: TextStyle(
                      color: app_colors.P.text,
                      fontSize: 20,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text(error,
                  style: TextStyle(
                      color: app_colors.P.muted, fontSize: 14, height: 1.4),
                  textAlign: TextAlign.center),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () {
                  restartAppCallback?.call();
                },
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
