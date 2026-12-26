import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../routes/settings_route_paths.dart';
import '../../theme/app_colors.dart' as app_colors;
import '../../widgets/responsive_app_shell.dart';

class SettingsHomeScreen extends StatelessWidget {
  const SettingsHomeScreen({super.key});

  static const _groups = <_SettingsGroup>[
    _SettingsGroup(
      title: 'Your profile',
      items: [
        _SettingsItem(
          title: 'Profile',
          description: 'Personal details and gaming profile',
          icon: Icons.person_outline_rounded,
          route: SettingsRoutePaths.profile,
        ),
        _SettingsItem(
          title: 'Digital Avatar',
          description: 'Customize your profile avatar',
          icon: Icons.view_in_ar_outlined,
          route: SettingsRoutePaths.digitalAvatar,
        ),
      ],
    ),
    _SettingsGroup(
      title: 'Preferences',
      items: [
        _SettingsItem(
          title: 'Privacy & Safety',
          description: 'Visibility, activity, and privacy controls',
          icon: Icons.lock_outline_rounded,
          route: SettingsRoutePaths.privacy,
        ),
        _SettingsItem(
          title: 'Close Friends',
          description: 'Choose who can see your private updates',
          icon: Icons.group_outlined,
          route: SettingsRoutePaths.closeFriends,
        ),
        _SettingsItem(
          title: 'Chats',
          description: 'Message expiry and chat backgrounds',
          icon: Icons.chat_bubble_outline_rounded,
          route: SettingsRoutePaths.chats,
        ),
        _SettingsItem(
          title: 'Notifications',
          description: 'Message and call alert preferences',
          icon: Icons.notifications_outlined,
          route: SettingsRoutePaths.notifications,
        ),
        _SettingsItem(
          title: 'Calls',
          description: 'Noise suppression and background blur',
          icon: Icons.call_outlined,
          route: SettingsRoutePaths.calls,
        ),
        _SettingsItem(
          title: 'Appearance',
          description: 'Light, dark, or system theme',
          icon: Icons.palette_outlined,
          route: SettingsRoutePaths.appearance,
        ),
      ],
    ),
    _SettingsGroup(
      title: 'Security & account',
      items: [
        _SettingsItem(
          title: 'Security',
          description: 'Password, app lock, and two-step verification',
          icon: Icons.shield_outlined,
          route: SettingsRoutePaths.security,
        ),
        _SettingsItem(
          title: 'Linked Devices',
          description: 'Review devices connected to your account',
          icon: Icons.devices_outlined,
          route: SettingsRoutePaths.linkedDevices,
        ),
        _SettingsItem(
          title: 'Account',
          description: 'Account options and permanent deletion',
          icon: Icons.manage_accounts_outlined,
          route: SettingsRoutePaths.account,
        ),
      ],
    ),
    _SettingsGroup(
      title: 'About',
      items: [
        _SettingsItem(
          title: 'About App',
          description: 'Version, release notes, and app reviews',
          icon: Icons.info_outline_rounded,
          route: SettingsRoutePaths.about,
        ),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) => ResponsiveAppShell(
        title: 'Settings',
        subtitle: 'Make BRO work the way you do',
        navIndex: 0, // Settings is no longer a primary nav destination
        showBottomNavigation: false,
        showNotifications: true,
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
              children: [
                for (final group in _groups) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
                    child: Text(
                      group.title,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: app_colors.muted,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                          ),
                    ),
                  ),
                  _SettingsGroupCard(
                    items: group.items,
                    onSelected: (route) => context.push(route),
                  ),
                  const SizedBox(height: 16),
                ],
              ],
            ),
          ),
        ),
      );
}

class _SettingsGroupCard extends StatelessWidget {
  const _SettingsGroupCard({required this.items, required this.onSelected});

  final List<_SettingsItem> items;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => Material(
        color: app_colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: app_colors.border.withValues(alpha: 0.35)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (var index = 0; index < items.length; index++) ...[
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                leading: Icon(items[index].icon, color: app_colors.volt),
                title: Text(items[index].title),
                subtitle: Text(items[index].description),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => onSelected(items[index].route),
              ),
              if (index < items.length - 1)
                Divider(
                  height: 1,
                  indent: 72,
                  color: app_colors.border.withValues(alpha: 0.35),
                ),
            ],
          ],
        ),
      );
}

class _SettingsGroup {
  const _SettingsGroup({required this.title, required this.items});

  final String title;
  final List<_SettingsItem> items;
}

class _SettingsItem {
  const _SettingsItem({
    required this.title,
    required this.description,
    required this.icon,
    required this.route,
  });

  final String title;
  final String description;
  final IconData icon;
  final String route;
}
