import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'admin/admin_dashboard_screen.dart';
import 'admin/admin_login_screen.dart';
import 'screens/auth/mfa_challenge_screen.dart';
import './services/core/supabase.dart';
import 'theme/app_colors.dart' as app_colors;
import 'theme/app_text.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  const supabaseKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  final uri = Uri.tryParse(supabaseUrl);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.host == 'your-project.supabase.co' ||
      !const {'https', 'http'}.contains(uri.scheme) ||
      supabaseKey.isEmpty) {
    runApp(const _ConfigurationApp());
    return;
  }

  await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);
  runApp(const AdminConsoleApp());
}

class AdminConsoleApp extends StatefulWidget {
  const AdminConsoleApp({super.key});

  @override
  State<AdminConsoleApp> createState() => _AdminConsoleAppState();
}

class _AdminConsoleAppState extends State<AdminConsoleApp> {
  late final _AdminAuthRefresh _authRefresh;
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _authRefresh = _AdminAuthRefresh();
    _router = GoRouter(
      initialLocation: '/admin',
      refreshListenable: _authRefresh,
      routes: [
        GoRoute(path: '/', builder: (_, __) => const SizedBox.shrink()),
        GoRoute(path: '/login', builder: (_, __) => const AdminLoginScreen()),
        GoRoute(
          path: '/mfa-challenge',
          builder: (context, __) => MfaChallengeScreen(
            onVerified: () => context.go('/admin'),
          ),
        ),
        GoRoute(
          path: '/admin',
          builder: (_, __) => const AdminDashboardScreen(),
        ),
      ],
      redirect: (_, state) {
        final location = state.matchedLocation;
        final signedIn = Supa.client.auth.currentSession != null;
        if (!signedIn) return location == '/login' ? null : '/login';
        if (Supa.needsMfaChallenge()) {
          return location == '/mfa-challenge' ? null : '/mfa-challenge';
        }
        if (location == '/' ||
            location == '/login' ||
            location == '/mfa-challenge') {
          return '/admin';
        }
        return null;
      },
    );
  }

  @override
  void dispose() {
    _router.dispose();
    _authRefresh.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
        title: 'BRO Operations Console',
        debugShowCheckedModeBanner: false,
        theme: _adminTheme(),
        routerConfig: _router,
      );
}

class _AdminAuthRefresh extends ChangeNotifier {
  _AdminAuthRefresh() {
    _subscription = Supa.authStateChanges.listen((_) => notifyListeners());
  }

  late final StreamSubscription<AuthState> _subscription;

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}

class _ConfigurationApp extends StatelessWidget {
  const _ConfigurationApp();

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'BRO Operations Console',
        debugShowCheckedModeBanner: false,
        theme: _adminTheme(),
        home: Scaffold(
          backgroundColor: app_colors.P.bg,
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.settings_ethernet,
                      color: app_colors.P.primary,
                      size: 40,
                    ),
                    const SizedBox(height: 20),
                    Text('Console configuration required',
                        style: AppText.heroTitle, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    const Text(
                      'Set SUPABASE_URL and SUPABASE_ANON_KEY for this web build. A service-role key must never be added to this console.',
                      textAlign: TextAlign.center,
                      style: AppText.body,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

ThemeData _adminTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: app_colors.P.primary,
    brightness: Brightness.dark,
  ).copyWith(
    primary: app_colors.P.primary,
    onPrimary: app_colors.P.darkOnAccent,
    secondary: app_colors.P.muted,
    surface: app_colors.P.surface,
    onSurface: app_colors.P.text,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: app_colors.P.bg,
    fontFamily: AppText.fontFamily,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: app_colors.P.surfaceLow,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: app_colors.P.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: app_colors.P.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: app_colors.P.primary, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        backgroundColor: app_colors.P.primary,
        foregroundColor: app_colors.P.darkOnAccent,
      ),
    ),
  );
}
