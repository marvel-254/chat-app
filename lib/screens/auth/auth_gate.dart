import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart' hide Presence;
import '../../theme/app_colors.dart' as app_colors;
import '../../services/supabase.dart';
import '../../services/profile_setup.dart';
import '../../services/linked_devices.dart';
import '../../services/app_boot_bridge.dart';
import '../../ui/errors.dart';
import 'login_screen.dart';
import 'widgets/bro_boot_surface.dart';

/// Callback type for restarting the app (set by main.dart to avoid circular imports).
RestartAppCallback? restartAppCallback;

typedef RestartAppCallback = void Function();

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  /// One-shot guard so the splash handoff fires exactly once, when auth
  /// settles, revealing the real screen (not the in-app boot surface).
  bool _readySent = false;

  void _markReady() {
    if (_readySent) return;
    _readySent = true;
    appBootReady();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: Supa.authStateChanges,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          reportBootStage('restore');
          return const BroBootSurface();
        }
        if (snapshot.hasError) {
          _markReady();
          return _AuthErrorState(error: friendlyErrorMessage(snapshot.error));
        }
        final event = snapshot.data?.event;
        if (event == AuthChangeEvent.passwordRecovery ||
            Supa.passwordRecoveryPending.value) {
          Supa.passwordRecoveryPending.value = true;
          return _RedirectPlaceholder(
            route: '/reset-password',
            onReady: _markReady,
          );
        }
        final session = snapshot.data?.session;
        if (session != null) {
          reportBootStage('auth');
          if (Supa.needsMfaChallenge()) {
            return _RedirectPlaceholder(
              route: '/mfa-challenge',
              onReady: _markReady,
            );
          }
          // Ensure last_seen is recorded on cold start
          unawaited(Supa.recordLastSeen());
          unawaited(LinkedDevices.registerCurrentDeviceSilently());
          // Resolve required profile setup before entering the app.
          return _ProfileSetupRedirect(
            key: ValueKey(session.user.id),
            onReady: _markReady,
          );
        }
        _markReady();
        return const LoginScreen();
      },
    );
  }
}

class _ProfileSetupRedirect extends StatefulWidget {
  const _ProfileSetupRedirect({super.key, required this.onReady});

  final VoidCallback? onReady;

  @override
  State<_ProfileSetupRedirect> createState() => _ProfileSetupRedirectState();
}

class _ProfileSetupRedirectState extends State<_ProfileSetupRedirect> {
  @override
  void initState() {
    super.initState();
    _resolveDestination();
  }

  Future<void> _resolveDestination() async {
    final destination = await postAuthDestination('/conversations');
    if (!mounted) return;
    context.go(destination);
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onReady?.call());
  }

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: SizedBox.expand(),
      );
}

/// Placeholder that navigates to [route] when auth state settles.
class _RedirectPlaceholder extends StatelessWidget {
  const _RedirectPlaceholder({required this.route, this.onReady});
  final String route;
  final VoidCallback? onReady;

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      context.go(route);
      // Fire the splash handoff on the next frame, after the redirect has
      // been requested, so the fade reveals the destination (not a blank
      // transitional Scaffold).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        onReady?.call();
      });
    });
    return const Scaffold(
      body: SizedBox.expand(),
    );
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
