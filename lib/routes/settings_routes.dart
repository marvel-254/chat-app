import 'package:go_router/go_router.dart';

import '../screens/settings/about_app_screen.dart';
import '../screens/settings/account_settings_screen.dart';
import '../screens/settings/appearance_settings_screen.dart';
import '../screens/settings/chats_settings_screen.dart';
import '../screens/settings/calls_settings_screen.dart';
import '../screens/settings/close_friends_screen.dart';
import '../screens/settings/digital_avatar_screen.dart';
import '../screens/settings/linked_devices_screen.dart';
import '../screens/settings/notification_settings_screen.dart';
import '../screens/settings/privacy_settings_screen.dart';
import '../screens/settings/profile_settings_screen.dart';
import '../screens/settings/settings_home_screen.dart';
import '../screens/settings/security_settings_screen.dart';
import 'settings_route_paths.dart';

List<RouteBase> buildSettingsRoutes() => [
      GoRoute(
        path: SettingsRoutePaths.home,
        builder: (_, __) => const SettingsHomeScreen(),
      ),
      GoRoute(
        path: SettingsRoutePaths.profile,
        builder: (_, __) => const ProfileSettingsScreen(),
      ),
      GoRoute(
        path: SettingsRoutePaths.privacy,
        builder: (_, __) => const PrivacySettingsScreen(),
      ),
      GoRoute(
        path: SettingsRoutePaths.chats,
        builder: (_, __) => const ChatsSettingsScreen(),
      ),
      GoRoute(
        path: SettingsRoutePaths.notifications,
        builder: (_, __) => const NotificationSettingsScreen(),
      ),
      GoRoute(
        path: SettingsRoutePaths.security,
        builder: (_, __) => const SecuritySettingsScreen(),
      ),
      GoRoute(
        path: SettingsRoutePaths.account,
        builder: (_, __) => const AccountSettingsScreen(),
      ),
      GoRoute(
        path: SettingsRoutePaths.about,
        builder: (_, __) => const AboutAppScreen(),
      ),
      GoRoute(
        path: SettingsRoutePaths.appearance,
        builder: (_, __) => const AppearanceSettingsScreen(),
      ),
      GoRoute(
        path: SettingsRoutePaths.closeFriends,
        builder: (_, __) => const CloseFriendsScreen(),
      ),
      GoRoute(
        path: SettingsRoutePaths.linkedDevices,
        builder: (_, __) => const LinkedDevicesScreen(),
      ),
      GoRoute(
        path: SettingsRoutePaths.digitalAvatar,
        builder: (_, __) => const DigitalAvatarScreen(),
      ),
      GoRoute(
        path: SettingsRoutePaths.calls,
        builder: (_, __) => const CallsSettingsScreen(),
      ),
    ];
