import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    hide Presence; // app's services/presence.dart takes precedence
import 'package:go_router/go_router.dart';
import 'services/logfire_telemetry.dart';
import 'services/app_lock_controller.dart';
import 'services/app_update.dart';
import 'services/update_check_coordinator.dart';
import 'screens/call_screen.dart';
import 'screens/livekit_call_screen.dart';
import 'screens/recent_calls_screen.dart';
import 'services/push_message_target.dart';
import 'screens/groups_screen.dart';
import 'screens/group_detail_screen.dart';
import 'screens/lock_gate.dart';
import 'screens/status_composer.dart';
import 'screens/status_screen.dart';
import 'screens/status_viewer.dart';
import 'screens/status_insights.dart';
import 'services/supabase.dart';
import 'services/profile_setup.dart';
import 'services/presence.dart';
import 'services/theme_mode.dart';
import 'services/appearance_settings.dart';
import 'services/push_notifications.dart';
import 'services/notification_channels.dart';
import 'services/connection_monitor.dart';
import 'services/offline_message_delivery.dart';
import 'services/offline_sync.dart';
import 'services/push_navigation.dart';
import 'services/incoming_call_poller.dart';
import 'models/profile.dart';
import 'ui/states.dart';
import 'ui/page_transitions.dart';
import 'app_constants.dart';
import 'theme/app_colors.dart' as app_colors;
export 'theme/app_colors.dart';
import 'screens/auth/auth_gate.dart' as auth_gate;
import 'screens/auth/startup_gate.dart';
import 'screens/auth/login_screen.dart';
import 'screens/auth/mfa_challenge_screen.dart';
import 'screens/auth/onboarding_screen.dart' as onboarding;
import 'screens/auth/profile_setup_screen.dart';
import 'screens/auth/confirmation_screen.dart';
import 'screens/auth/reset_password_screen.dart';
import 'screens/auth/auth_callback_screen.dart';
import 'screens/chat/conversation_list_screen.dart';
import 'screens/chat/suggest_friends_screen.dart';
import 'screens/chat/chat_screen.dart';

import 'screens/profile/user_profile_screen.dart';
import 'screens/settings/friendship_timeline_screen.dart';
import 'routes/settings_routes.dart';
import 'routes/notification_routes.dart';
import 'routes/posts_routes.dart';
import 'navigation/app_destinations.dart';
import 'navigation/app_navigation_shell.dart';
import 'services/app_boot_bridge.dart';

// Set the restart callback so auth_gate.dart can restart the app without importing BroApp
void _restartApp() {
  runApp(const BroApp());
}

// Initialize the callback early (called from main before runApp)
void _setupAuthGateCallback() {
  auth_gate.restartAppCallback = _restartApp;
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Keep pushed detail URLs and browser back aligned with the visible route.
  if (kIsWeb) GoRouter.optionURLReflectsImperativeAPIs = true;

  // Initialize Logfire telemetry (non-blocking)
  bootstrapLogfireTelemetry();

  const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  const supabaseKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  reportBootStage('network');
  final uri = Uri.tryParse(supabaseUrl);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.host == 'your-project.supabase.co' ||
      !const {'https', 'http'}.contains(uri.scheme) ||
      supabaseKey.isEmpty) {
    runApp(const BackendConfigurationApp());
    return;
  }

  await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);
  reportBootStage('init');
  _setupAuthGateCallback();
  final launchUri = Uri.base;

  // Paint a branded Flutter surface before doing any profile network work.
  // The router is built only after this gate succeeds, so it never observes
  // an uninitialized session or a half-loaded onboarding state.
  runApp(StartupGate(
    initialize: _initializeAppState,
    onReady: () {
      runApp(const BroApp());
      WidgetsBinding.instance.addPostFrameCallback((_) => appBootReady());
      // Neither service is required for the first frame; start them after paint.
      unawaited(_initializeSentry());
      unawaited(_initializePush(launchUri));
    },
  ));
}

/// Initialize state that is safe to load after the first Flutter frame.
///
/// The profile request starts alongside the local preference reads. It is
/// awaited before the router is built so profile-setup redirects retain their
/// existing fail-closed behavior, but a slow request cannot block `runApp`.
Future<void> _initializeAppState() async {
  final profileStatus = refreshProfileSetupStatus(force: true);
  await Future.wait<void>([
    onboarding.loadOnboardingStatus(),
    ThemeModeService.init(),
    AppearanceSettingsService.init(),
  ]);
  await profileStatus;
}

Future<void> _initializeSentry() async {
  try {
    await SentryFlutter.init(
      (options) {
        options.dsn =
            'https://fd8f1fbe2d70d8f8dcd5d5434a361ab5@o4510827799707648.ingest.de.sentry.io/4512197248745552';
        options.environment = kReleaseMode ? 'production' : 'development';
        options.release = const String.fromEnvironment(
          'APP_RELEASE',
          defaultValue: 'bro@dev',
        );
        options.dist = buildNumber.isEmpty ? null : buildNumber;
        options.sendDefaultPii = false;
        options.tracesSampleRate = kReleaseMode ? 0.1 : 1.0;
        options.debug = false;
      },
    );
  } catch (e) {
    debugPrint('Sentry could not start: $e');
  }
}

Future<void> _initializePush(Uri launchUri) async {
  try {
    await PushNotifications.initialize(launchUri: launchUri);
  } catch (e) {
    debugPrint('Notifications could not start. Chat is still available.');
    unawaited(
      () async {
        try {
          await Sentry.captureException(
            Exception('PushNotifications.initialize failed: $e'),
          );
        } catch (_) {}
      }(),
    );
  }
  try {
    // Per-conversation Android channels (Phase 2) so dynamic FCM
    // channel_id payloads are accepted; no-op on iOS/web.
    await NotificationChannels.initialize(
      onAction: (conversationId, action) {
        debugPrint('[NotificationChannels] action=$action for $conversationId');
        if (action == 'mark_read' && conversationId.isNotEmpty) {
          // Mark the conversation as read via the shared Supa helper.
          unawaited(Supa.markRead(conversationId));
        }
        // 'reply' is handled by the OS system UI (RemoteInput) and routed
        // through PushNavigation; local handling arrives in Phase 3.
      },
    );
  } catch (e) {
    debugPrint('Notification channels could not start. Push still works.');
    // Channels are important for per-conversation push grouping on Android;
    // surface the failure so it is not silently lost.
    unawaited(
      () async {
        try {
          await Sentry.captureException(
            Exception('NotificationChannels.initialize failed: $e'),
          );
        } catch (_) {}
      }(),
    );
  }
}

class _P {
  // Dark theme (default) - existing values
  static const bg = app_colors.bg;
  static const surface = app_colors.surface;
  static const surfaceHigh = app_colors.surfaceHigh;
  static const border = app_colors.border;
  static const text = app_colors.text;
  static const muted = app_colors.muted;
  static const primary = app_colors.volt;
  static const darkOnAccent = app_colors.darkOnVolt;

  // Light theme palette
  static const lightBg = app_colors.P.lightBg;
  static const lightSurface = app_colors.P.lightSurface;
  static const lightSurfaceHigh = app_colors.P.lightSurfaceHigh;
  static const lightBorder = app_colors.P.lightBorder;
  static const lightText = app_colors.P.lightText;
  static const lightPrimary = app_colors.P.lightPrimary;
  static const lightOnVolt = app_colors.P.lightOnVolt;
}

class BackendConfigurationApp extends StatelessWidget {
  const BackendConfigurationApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BRO setup required',
      theme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(
        backgroundColor: _P.bg,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: _P.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Icon(
                      Icons.settings_ethernet_rounded,
                      color: _P.primary,
                      size: 36,
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Backend Not Configured',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _P.text,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'This APK was built without Supabase credentials. Use the build script to include them:',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: _P.muted, height: 1.6),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _P.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _P.border.withValues(alpha: 0.3),
                      ),
                    ),
                    child: const Text(
                      './scripts/build.sh apk',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _P.primary,
                        fontFamily: 'monospace',
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Make sure .env.local contains SUPABASE_URL and SUPABASE_ANON_KEY.',
                    textAlign: TextAlign.center,
                    style:
                        TextStyle(color: _P.muted, fontSize: 12, height: 1.5),
                  ),
                  if (buildNumber.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text(
                      'build $buildNumber',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: _P.muted, fontSize: 11),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final _rootNav = GlobalKey<NavigatorState>();

final _router = GoRouter(
  navigatorKey: _rootNav,
  initialLocation: '/',
  routes: [
    GoRoute(path: '/', builder: (_, __) => const auth_gate.AuthGate()),
    GoRoute(
      path: '/onboarding',
      builder: (_, __) => const onboarding.OnboardingScreen(),
    ),
    GoRoute(
      path: '/profile-setup',
      builder: (_, __) => const ProfileSetupScreen(),
    ),
    GoRoute(path: '/circles', redirect: (_, __) => AppNav.groupsRoute),
    GoRoute(path: '/bestie', redirect: (_, __) => AppNav.chatsRoute),
    GoRoute(path: '/explore', redirect: (_, __) => AppNav.chatsRoute),
    GoRoute(path: '/post/:postId', redirect: (_, state) => '/posts/${state.pathParameters['postId']}'),
    GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
    GoRoute(
      path: '/reset-password',
      builder: (_, __) => const ResetPasswordScreen(),
    ),
    GoRoute(
      path: '/mfa-challenge',
      builder: (_, __) => const MfaChallengeScreen(),
    ),
    GoRoute(
      path: '/confirm',
      builder: (_, state) => ConfirmationScreen(
        email: state.extra is String ? state.extra as String : '',
      ),
    ),
    GoRoute(
      path: '/auth/callback',
      builder: (_, __) => const AuthCallbackScreen(),
    ),
    StatefulShellRoute.indexedStack(
      builder: (_, __, shell) => AppNavigationShell(navigationShell: shell),
      branches: [
        StatefulShellBranch(routes: [
          GoRoute(path: AppNav.chatsRoute, builder: (_, __) => const ConversationListScreen()),
          GoRoute(path: '/chat/:conversationId', builder: (_, state) => ChatScreen(
            key: ValueKey(state.pathParameters['conversationId']),
            conversationId: state.pathParameters['conversationId']!,
            initialPeer: state.extra is Profile ? state.extra as Profile : null,
          )),
          GoRoute(path: '/suggest-friends', builder: (_, __) => const SuggestFriendsScreen()),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(path: AppNav.groupsRoute, builder: (_, __) => const GroupsScreen(), routes: [
            GoRoute(path: ':groupId', builder: (_, state) =>
              GroupDetailScreen(key: ValueKey(state.pathParameters['groupId']),
                groupId: state.pathParameters['groupId']!)),
          ]),
        ]),
        StatefulShellBranch(routes: [buildPostsRoute()]),
        StatefulShellBranch(routes: [
          GoRoute(path: AppNav.callsRoute, builder: (_, state) => RecentCallsScreen(
            key: ValueKey(state.uri),
            highlight: PushMessageTarget.isId(state.uri.queryParameters['id'])
              ? state.uri.queryParameters['id'] : null,
          )),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(path: AppNav.statusRoute, builder: (_, __) => const StatusScreen(), routes: [
            GoRoute(path: 'new', builder: (_, state) => StatusComposerScreen(
              initialSource: state.uri.queryParameters['source'])),
            GoRoute(path: 'view/:userId', builder: (_, state) => StatusViewerScreen(
              key: ValueKey(state.pathParameters['userId']),
              userId: state.pathParameters['userId']!,
              peerUserIds: state.extra is List
                ? (state.extra as List).whereType<String>().toList()
                : const <String>[])),
            GoRoute(path: 'insights/:statusId', builder: (_, state) => StatusInsightsScreen(
              key: ValueKey(state.pathParameters['statusId']),
              statusId: state.pathParameters['statusId']!, ownerUserId: state.uri.queryParameters['owner'])),
          ]),
        ]),
      ],
    ),
    ...buildSettingsRoutes(),
    ...buildNotificationRoutes(),
    GoRoute(
      path: '/call/:conversationId',
      redirect: (context, state) =>
          state.extra is Profile ? null : '/recent-calls',
      builder: (_, state) {
        final useLiveKit = const bool.fromEnvironment('USE_LIVEKIT');
        if (useLiveKit) {
          return LiveKitCallScreen(
            conversationId: state.pathParameters['conversationId']!,
            peer: state.extra as Profile,
            callId: state.uri.queryParameters['id']!,
            video: state.uri.queryParameters['video'] == 'true',
            outgoing: state.uri.queryParameters['outgoing'] == 'true',
            autoAccept: state.uri.queryParameters['autoAccept'] == 'true',
          );
        }
        return CallScreen(
          conversationId: state.pathParameters['conversationId']!,
          peer: state.extra as Profile,
          callId: state.uri.queryParameters['id']!,
          video: state.uri.queryParameters['video'] == 'true',
          outgoing: state.uri.queryParameters['outgoing'] == 'true',
        );
      },
    ),
    GoRoute(
      path: '/profile/:userId',
      builder: (_, state) =>
          UserProfileScreen(key: ValueKey(state.pathParameters['userId']),
            userId: state.pathParameters['userId']!),
    ),
    GoRoute(
      path: '/friendship-timeline/:userId',
      builder: (_, state) => FriendshipTimelineScreen(
        key: ValueKey(state.pathParameters['userId']),
        peerId: state.pathParameters['userId']!,
        peer: state.extra is Profile ? state.extra as Profile : null,
      ),
    ),
  ],
  redirect: (context, state) {
    // Web app is served under /app/ (vercel rewrite). Normalise /app/<path>
    // back onto the app's route table so shared post URLs (and any other
    // /app/ deep link) open the right screen directly.
    final rawPath = state.uri.path;
    if (rawPath == '/app' || rawPath.startsWith('/app/')) {
      final stripped = rawPath.substring(4);
      final normalized = '${stripped.isEmpty ? '/' : stripped}${state.uri.hasQuery ? '?${state.uri.query}' : ''}';
      return normalized;
    }
    // App Lock gate: protected routes must never render while the app is
    // locked. The lock overlay covers everything, but this redirect closes
    // the deep-link/push window where the overlay might not yet have mounted
    // (e.g. a push tapped before the first frame). It routes to the (locked)
    // conversations shell rather than the protected destination.
    final lockedRef = AppLockController.instance.locked;
    if (lockedRef.value &&
        AppLockController.isProtectedLocation(state.uri.toString())) {
      return '/conversations';
    }
    final authed = Supa.currentUser != null;
    final location = state.matchedLocation;
    final isOnboarding = location == '/onboarding';
    final loggingIn = location == '/login';
    final resettingPassword = location == '/reset-password';
    final mfaChallenge = location == '/mfa-challenge';
    final authCallback = location == '/auth/callback';
    final confirmation = location == '/confirm';
    final isProfileSetup = location == '/profile-setup';
    if (!authed) {
      if (!onboarding.onboardingCompleted) {
        return isOnboarding ? null : '/onboarding';
      }
      if (isOnboarding) return '/login';
      if (!loggingIn &&
          !resettingPassword &&
          !authCallback &&
          !confirmation) {
        final redirect = Uri.encodeComponent(state.uri.toString());
        return '/login?redirect=$redirect';
      }
      return null;
    }
    if (Supa.passwordRecoveryPending.value) {
      return resettingPassword ? null : '/reset-password';
    }
    if (Supa.needsMfaChallenge()) {
      return mfaChallenge ? null : '/mfa-challenge';
    }
    // Do not let a restored session or a deep link bypass required profile
    // setup. The setup screen resolves a null status and routes back here when
    // the persisted profile is already complete.
    final setupRequired = profileSetupRequired.value;
    if (setupRequired == null && !isProfileSetup) {
      return '/profile-setup';
    }
    if (setupRequired == true && !isProfileSetup) {
      return '/profile-setup';
    }
    if (setupRequired == false && isProfileSetup) {
      return '/conversations';
    }
    if (isOnboarding ||
        loggingIn ||
        mfaChallenge ||
        confirmation ||
        (location.startsWith('/call/') &&
            (state.extra is! Profile ||
                !PushMessageTarget.isId(state.uri.queryParameters['id'])))) {
      return '/conversations';
    }
    return null;
  },
);

class BroApp extends StatefulWidget {
  const BroApp({super.key});

  @override
  State<BroApp> createState() => _BroAppState();
}

class _BroAppState extends State<BroApp> with WidgetsBindingObserver {
  bool _appLocked = false;
  bool _foreground = true;
  StreamSubscription<AuthState>? _authSub;
  Timer? _updateCheckTimer;
  OfflineSyncCoordinator? _offlineSync;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ConnectionMonitor.start();
    final offlineDelivery = OfflineMessageDelivery(
      onDelivered: (item) async {
        if (item.content.startsWith('offline_attachment:') ||
            Supa.currentUser?.id != item.senderId) {
          return;
        }
        await Supa.clearDraftIfMatches(
          item.conversationId,
          item.content,
        );
      },
    );
    _offlineSync = OfflineSyncCoordinator(
      currentAccountId: () => Supa.currentUser?.id,
      online: ConnectionMonitor.isOnline,
      accountChanges: Supa.authStateChanges.map(
        (_) => Supa.currentUser?.id,
      ),
      send: offlineDelivery.deliver,
      onSynchronized: () async {
        Supa.triggerConversationRefresh();
        await Supa.refreshActiveMessages();
      },
    );
    unawaited(_offlineSync!.start());
    Presence.bind();
    IncomingCallPoller.start(
      navigatorKey: _rootNav,
      router: _router,
    );
    _authSub = Supa.authStateChanges.listen((state) {
      if (state.event == AuthChangeEvent.passwordRecovery) {
        Supa.passwordRecoveryPending.value = true;
        Presence.resume();
        _router.go('/reset-password');
      } else if (state.session != null) {
        Presence.resume();
        unawaited(
          AppLockController.instance.onAccountChanged(signedIn: true),
        );
        unawaited(
          _syncProfileSetup(
            force: state.event != AuthChangeEvent.initialSession,
          ),
        );
      } else {
        resetProfileSetupStatus();
        Supa.passwordRecoveryPending.value = false;
        Presence.unbind();
        IncomingCallPoller.closeIncoming();
        unawaited(
          AppLockController.instance.onAccountChanged(signedIn: false),
        );
      }
    });
    PushNavigation.initialize(_router);
    unawaited(AppLockController.instance.init());
    AppLockController.instance.locked.addListener(_onLockedChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybePromptUpdate());
    _startBackgroundUpdateChecks();
  }

  Future<void> _syncProfileSetup({bool force = false}) async {
    final uid = currentAuthenticatedUserId();
    if (uid == null ||
        Supa.passwordRecoveryPending.value ||
        Supa.needsMfaChallenge()) {
      return;
    }
    final required = await refreshProfileSetupStatus(force: force);
    if (!mounted || currentAuthenticatedUserId() != uid || !required) return;
    final path = _router.routeInformationProvider.value.uri.path;
    if (path != '/profile-setup') _router.go('/profile-setup');
  }

  void _onLockedChanged() {
    if (!mounted) return;
    final locked = AppLockController.instance.isLocked;
    setState(() => _appLocked = locked);
    IncomingCallPoller.setAppLocked(locked);
  }

  Future<void> _maybePromptUpdate() async {
    await Future<void>.delayed(const Duration(seconds: 2));
    final ctx = _rootNav.currentContext;
    if (ctx == null || !ctx.mounted || !mounted) return;
    try {
      await _promptForUpdate(ctx);
    } catch (_) {
      // Silently ignore update prompt failures on startup.
    }
  }

  /// Resolve an update via the coordinator (throttle/ETag/states/ABI) and
  /// present it with the existing dialog. Returns false if there is nothing
  /// to show (up-to-date, throttled, offline, rate-limited, or no compatible
  /// APK for this device).
  Future<bool> _promptForUpdate(BuildContext ctx, {bool force = false}) async {
    final result =
        await AppUpdate.checkWithCoordinator(currentVersion: appVersion, force: force);
    final info = _coordinatedToInfo(result);
    if (info == null || !ctx.mounted) return false;
    await AppUpdate.promptIfNeeded(
      context: ctx,
      currentVersion: appVersion,
      latest: info,
      forcePrompt: force,
    );
    return true;
  }

  /// Map a coordinated result to the dialog payload, or null when the device
  /// cannot install the release (ambiguous/incompatible APK or missing digest).
  AppUpdateInfo? _coordinatedToInfo(CoordinatedCheck result) =>
      AppUpdate.coordinatedToInfo(result);

  /// Start periodic background update checks (every 6 hours).
  /// The initial startup check runs from [_maybePromptUpdate].
  void _startBackgroundUpdateChecks() {
    _updateCheckTimer = Timer.periodic(
      AppUpdate.checkInterval,
      (_) => unawaited(_backgroundUpdateCheck()),
    );
  }

  Future<void> _backgroundUpdateCheck() async {
    final ctx = _rootNav.currentContext;
    if (ctx == null || !ctx.mounted) return;
    try {
      final didPrompt = await _promptForUpdate(ctx, force: false);
      if (!didPrompt || !mounted || !_foreground) return;
    } catch (_) {
      // Silently ignore background check failures.
    }
  }

  @override
  void dispose() {
    _updateCheckTimer?.cancel();
    IncomingCallPoller.dispose();
    _authSub?.cancel();
    Presence.unbind();
    WidgetsBinding.instance.removeObserver(this);
    AppLockController.instance.dispose();
    unawaited(_offlineSync?.dispose());
    unawaited(ConnectionMonitor.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    // Let the central controller own locking decisions; this widget keeps
    // only the app-wide side effects (polling, presence, NTP refresh).
    AppLockController.instance.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      IncomingCallPoller.onForeground();
      Presence.resume();
      PushNotifications.refresh();
      unawaited(_offlineSync?.synchronize());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      IncomingCallPoller.onBackground();
      IncomingCallPoller.closeIncoming();
      Presence.pause();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      alignment: Alignment.topLeft,
      children: [
        ValueListenableBuilder<AppThemeMode>(
          valueListenable: ThemeModeService.mode,
          builder: (context, mode, _) {
            return ValueListenableBuilder<AppearanceSettings>(
              valueListenable: AppearanceSettingsService.settings,
              builder: (context, appearance, _) {
                return MaterialApp.router(
                  title: 'BRO',
                  debugShowCheckedModeBanner: false,
                  scaffoldMessengerKey: appScaffoldMessengerKey,
                  routerConfig: _router,
                  themeMode: mode.toThemeMode,
                  theme: applyAppearanceTheme(
                      ThemeData(
                        useMaterial3: true,
                        brightness: Brightness.light,
                        pageTransitionsTheme: const PageTransitionsTheme(
                          builders: {
                            TargetPlatform.android: BroPageTransitionsBuilder(),
                            TargetPlatform.iOS: BroPageTransitionsBuilder(),
                            TargetPlatform.linux: BroPageTransitionsBuilder(),
                            TargetPlatform.macOS: BroPageTransitionsBuilder(),
                            TargetPlatform.windows: BroPageTransitionsBuilder(),
                            TargetPlatform.fuchsia: BroPageTransitionsBuilder(),
                          },
                        ),
                        fontFamily: 'Space Grotesk',
                        scaffoldBackgroundColor: _P.lightBg,
                        colorScheme: ColorScheme.light(
                          primary: _P.lightPrimary,
                          onPrimary: _P.lightOnVolt,
                          surface: _P.lightSurface,
                          surfaceContainerHighest: _P.lightSurfaceHigh,
                          onSurface: _P.lightText,
                          outline: _P.lightBorder,
                        ),
                        appBarTheme: const AppBarTheme(
                          backgroundColor: _P.lightSurface,
                          surfaceTintColor: Colors.transparent,
                          elevation: 0,
                          titleTextStyle: TextStyle(
                            color: _P.lightText,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        cardTheme: CardThemeData(
                          color: _P.lightSurface,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                                color: _P.lightBorder.withValues(alpha: 0.35)),
                          ),
                        ),
                        dialogTheme: DialogThemeData(
                          backgroundColor: _P.lightSurface,
                          surfaceTintColor: Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                            side: BorderSide(
                                color: _P.lightBorder.withValues(alpha: 0.4)),
                          ),
                          titleTextStyle: const TextStyle(
                            color: _P.lightText,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        bottomSheetTheme: const BottomSheetThemeData(
                          backgroundColor: _P.lightSurface,
                          surfaceTintColor: Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.vertical(top: Radius.circular(24)),
                          ),
                        ),
                        snackBarTheme: SnackBarThemeData(
                          backgroundColor: _P.lightSurfaceHigh,
                          contentTextStyle:
                              const TextStyle(color: _P.lightText),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                        dividerTheme: DividerThemeData(
                          color: _P.lightBorder.withValues(alpha: 0.4),
                          space: 1,
                          thickness: 1,
                        ),
                        floatingActionButtonTheme:
                            FloatingActionButtonThemeData(
                          backgroundColor: _P.lightPrimary,
                          foregroundColor: _P.lightOnVolt,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          elevation: 4,
                        ),
                        textTheme: const TextTheme(
                            bodyMedium: TextStyle(color: _P.lightText)),
                      ),
                      appearance),
                  darkTheme: applyAppearanceTheme(
                      ThemeData(
                        useMaterial3: true,
                        brightness: Brightness.dark,
                        pageTransitionsTheme: const PageTransitionsTheme(
                          builders: {
                            TargetPlatform.android: BroPageTransitionsBuilder(),
                            TargetPlatform.iOS: BroPageTransitionsBuilder(),
                            TargetPlatform.linux: BroPageTransitionsBuilder(),
                            TargetPlatform.macOS: BroPageTransitionsBuilder(),
                            TargetPlatform.windows: BroPageTransitionsBuilder(),
                            TargetPlatform.fuchsia: BroPageTransitionsBuilder(),
                          },
                        ),
                        fontFamily: 'Space Grotesk',
                        scaffoldBackgroundColor: _P.bg,
                        colorScheme: ColorScheme.dark(
                          primary: _P.primary,
                          onPrimary: _P.darkOnAccent,
                          surface: _P.surface,
                          surfaceContainerHighest: _P.surfaceHigh,
                          onSurface: _P.text,
                          outline: _P.border,
                        ),
                        appBarTheme: const AppBarTheme(
                          backgroundColor: _P.bg,
                          surfaceTintColor: Colors.transparent,
                          elevation: 0,
                          titleTextStyle: TextStyle(
                            color: _P.text,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        cardTheme: CardThemeData(
                          color: _P.surface,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                                color: _P.border.withValues(alpha: 0.35)),
                          ),
                        ),
                        dialogTheme: DialogThemeData(
                          backgroundColor: _P.surface,
                          surfaceTintColor: Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                            side: BorderSide(
                                color: _P.border.withValues(alpha: 0.4)),
                          ),
                          titleTextStyle: const TextStyle(
                            color: _P.text,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        bottomSheetTheme: const BottomSheetThemeData(
                          backgroundColor: _P.surface,
                          surfaceTintColor: Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.vertical(top: Radius.circular(24)),
                          ),
                        ),
                        snackBarTheme: SnackBarThemeData(
                          backgroundColor: _P.surfaceHigh,
                          contentTextStyle: const TextStyle(color: _P.text),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                        dividerTheme: DividerThemeData(
                          color: _P.border.withValues(alpha: 0.4),
                          space: 1,
                          thickness: 1,
                        ),
                        floatingActionButtonTheme:
                            FloatingActionButtonThemeData(
                          backgroundColor: _P.primary,
                          foregroundColor: _P.darkOnAccent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          elevation: 4,
                        ),
                        textTheme: const TextTheme(
                            bodyMedium: TextStyle(color: _P.text)),
                      ),
                      appearance),
                  builder: (context, child) {
                    final media = MediaQuery.of(context);
                    final reduced = appearance.reduceMotion;
                    final textScaler = appearance.textScale == 1.0
                        ? media.textScaler
                        : TextScaler.linear(
                            media.textScaler.scale(1.0) * appearance.textScale);
                    return MediaQuery(
                      data: media.copyWith(
                        disableAnimations: reduced,
                        highContrast:
                            appearance.highContrast || media.highContrast,
                        textScaler: textScaler,
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (child != null) child,
                          const Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: OfflineBanner(),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            );
          },
        ),
        if (_appLocked)
          LockGate(
            title: 'BRO is locked',
            reason: 'Unlock BRO',
            onUnlocked: AppLockController.instance.onUnlocked,
          ),
      ],
    );
  }
}
