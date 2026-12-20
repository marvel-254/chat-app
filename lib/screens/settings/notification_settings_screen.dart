import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../services/notification_preferences.dart';
import '../../services/push_notifications.dart';
import '../../services/supabase.dart';
import '../../ui/errors.dart';
import '../../widgets/responsive_app_shell.dart';

/// Full BRO notification preferences screen (Layer 2 intelligence switches).
///
/// Beyond the existing messages/calls on/off, this adds the new sections:
///   • Sound & vibration (global + per-category)
///   • Message previews (show/hide content in alerts)
///   • Quiet hours (scheduled silence with timezone + days)
///   • Priority policy (favourite contacts that bump DMs/mentions)
///   • Per-conversation overrides are managed in the chat list/header; this
///     screen surfaces the ones that apply app-wide.
///
/// Privacy invariant (unchanged): alerts never include message text or the
/// sender's name — the previews toggle only affects the snackbar/banner native
/// notification title we show, never message content on the server.
class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  late final String _owner;
  NotificationPreferences? _prefs;
  bool _busy = false;
  bool _loading = true;
  Object? _loadError;
  bool get _current => mounted && Supa.currentUser?.id == _owner;

  @override
  void initState() {
    super.initState();
    _owner = Supa.currentUser!.id;
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final prefs = await NotificationPreferencesService.load(_owner);
      if (_current) {
        setState(() {
          _prefs = prefs;
          _loading = false;
          _loadError = null;
        });
      }
    } catch (e) {
      if (_current) {
        setState(() {
          _loading = false;
          _loadError = e;
        });
      }
    }
  }

  void _notice(String text) {
    if (_current) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _save(String key, dynamic value) async {
    if (!_current || _busy) return;
    setState(() => _busy = true);
    try {
      final updated =
          await NotificationPreferencesService.update(_owner, {key: value});
      if (_current) setState(() => _prefs = updated);
    } catch (_) {
      _notice('Could not save your preference.');
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _retry() async {
    if (!_current) return;
    setState(() => _busy = true);
    final ready = await PushNotifications.retryInitialization();
    if (_current) setState(() => _busy = false);
    _notice(ready
        ? 'Push is ready. Tap enable to finish.'
        : PushNotifications.initializationError ??
            'Push is still unavailable on this device.');
  }

  Future<void> _enable() async {
    try {
      await PushNotifications.enable();
      _notice('Notifications enabled on this device.');
    } catch (_) {
      _notice(
        'Notifications are unavailable or blocked. Check your browser or device settings and connection.',
      );
    }
  }

  Future<void> _pickQuietHours() async {
    if (!_current || _busy) return;
    final initial = _prefs?.quietHours ?? const <String, dynamic>{};
    final time = TimeOfDay(
      hour: int.tryParse(initial['start']?.split(':').first ?? '') ?? 22,
      minute: int.tryParse(initial['start']?.split(':').last ?? '') ?? 30,
    );
    final picked = await showTimePicker(context: context, initialTime: time);
    if (picked == null || !mounted) return;
    final end = TimeOfDay(
      hour: int.tryParse(initial['end']?.split(':').first ?? '') ?? 7,
      minute: int.tryParse(initial['end']?.split(':').last ?? '') ?? 30,
    );
    final endPicked =
        await showTimePicker(context: context, initialTime: end);
    if (endPicked == null || !mounted) return;
    final quiet = {
      ...initial,
      'start': '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}',
      'end': '${endPicked.hour.toString().padLeft(2, '0')}:${endPicked.minute.toString().padLeft(2, '0')}',
      'timezone': 'UTC',
      'days': [1, 2, 3, 4, 5, 6, 7],
    };
    await _save('quiet_hours', quiet);
  }

  Future<void> _toggleQuietHoursEnabled(bool enabled) async {
    final quiet = {
      ...(_prefs?.quietHours ?? const <String, dynamic>{}),
      'enabled': enabled,
      if (!enabled) 'days': _prefs?.quietHours['days'] ?? [1,2,3,4,5,6,7],
    };
    if (!enabled && (_prefs?.quietHours['start'] == null)) {
      quiet['start'] = '22:30';
      quiet['end'] = '07:30';
      quiet['timezone'] = 'UTC';
      quiet['days'] = [1, 2, 3, 4, 5, 6, 7];
    }
    await _save('quiet_hours', quiet);
  }

  @override
  Widget build(BuildContext context) => ResponsiveAppShell(
        title: 'Notifications',
        navIndex: 0,
        showBottomNavigation: false,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/settings');
            }
          },
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'Get alerts for new messages and calls even when BRO is not open. Alerts never include message text or the sender’s name.',
                ),
                const SizedBox(height: 12),
                if (PushNotifications.available)
                  FilledButton(
                    onPressed: _busy ? null : _enable,
                    child: const Text('Enable notifications on this device'),
                  )
                else
                  Text(PushNotifications.initializationError ??
                      'Push is not configured for this build or platform.'),
                if (PushNotifications.configured &&
                    !PushNotifications.available &&
                    PushNotifications.initializationError != null)
                  TextButton(
                    onPressed: _busy ? null : _retry,
                    child: const Text('Try again'),
                  ),
                const SizedBox(height: 16),
                if (_loading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: CircularProgressIndicator(),
                    ),
                  )
                else if (_loadError != null)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.error_outline,
                              size: 48,
                              color: Theme.of(context).colorScheme.error),
                          const SizedBox(height: 12),
                          Text(
                            'Could not load preferences',
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                                fontSize: 15),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            friendlyErrorMessage(_loadError!),
                            style: TextStyle(
                                color:
                                    Theme.of(context).colorScheme.onSurfaceVariant,
                                fontSize: 13),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: _load,
                            icon: const Icon(Icons.refresh, size: 18),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  ..._buildSections(),
              ],
            ),
          ),
        ),
      );

  /// The settings list, split into labelled sections with a device-enable header.
  List<Widget> _buildSections() {
    final prefs = _prefs;
    final quiet = prefs?.quietHours ?? const <String, dynamic>{};
    final quietEnabled = quiet['enabled'] as bool? ?? false;
    final quietStart = quiet['start'] as String? ?? '22:30';
    final quietEnd = quiet['end'] as String? ?? '07:30';
    final quietDays = ((quiet['days'] as List?)?.length ?? 7) == 7
        ? 'Every day'
        : 'Selected days';
    final favouriteCount =
        (prefs?.favouriteContactIds ?? const {}).length;

    return [
      _SectionHeader('Categories'),
      SwitchListTile(
        title: const Text('Direct messages'),
        subtitle: const Text('Messages and reminders from individuals'),
        secondary: const Icon(Icons.chat_bubble_outline),
        value: prefs?.messagesEnabled ?? true,
        onChanged: _busy ? null : (v) => _save('messages', v),
      ),
      SwitchListTile(
        title: const Text('Calls'),
        subtitle: const Text('Incoming and missed calls'),
        secondary: const Icon(Icons.phone_outlined),
        value: prefs?.callsEnabled ?? true,
        onChanged: _busy ? null : (v) => _save('calls', v),
      ),
      SwitchListTile(
        title: const Text('Groups'),
        subtitle: const Text('Group messages and announcements'),
        secondary: const Icon(Icons.groups_outlined),
        value: true,
        onChanged: _busy ? null : (v) => _save('groups', v),
      ),
      SwitchListTile(
        title: const Text('Mentions'),
        subtitle: const Text('Direct @mentions and replies to you'),
        secondary: const Icon(Icons.alternate_email),
        value: true,
        onChanged: _busy ? null : (v) => _save('mentions', v),
      ),
      SwitchListTile(
        title: const Text('Social activity'),
        subtitle: const Text('Reactions and interaction updates'),
        secondary: const Icon(Icons.thumb_up_outlined),
        value: true,
        onChanged: _busy ? null : (v) => _save('social', v),
      ),
      const Divider(),
      _SectionHeader('Alerts'),
      SwitchListTile(
        title: const Text('Sound'),
        subtitle: const Text('Play a sound for new alerts'),
        secondary: const Icon(Icons.volume_up_outlined),
        value: prefs?.soundEnabled ?? true,
        onChanged: _busy ? null : (v) => _save('sound_enabled', v),
      ),
      SwitchListTile(
        title: const Text('Vibration'),
        subtitle: const Text('Vibrate when an alert arrives'),
        secondary: const Icon(Icons.vibration),
        value: prefs?.vibrationEnabled ?? true,
        onChanged: _busy ? null : (v) => _save('vibration_enabled', v),
      ),
      SwitchListTile(
        title: const Text('Message previews'),
        subtitle: const Text('Show notification content on the lock screen'),
        secondary: const Icon(Icons.visibility_outlined),
        value: prefs?.previewsEnabled ?? true,
        onChanged: _busy ? null : (v) => _save('previews_enabled', v),
      ),
      const Divider(),
      _SectionHeader('Quiet hours'),
      SwitchListTile(
        title: const Text('Quiet hours'),
        subtitle: quietEnabled
            ? Text('$quietStart – $quietEnd · $quietDays')
            : const Text('Silence non-urgent alerts during a schedule'),
        secondary: const Icon(Icons.nightlight_outlined),
        value: quietEnabled,
        onChanged: _busy ? null : _toggleQuietHoursEnabled,
      ),
      if (quietEnabled)
        ListTile(
          title: const Text('Schedule'),
          subtitle: Text('$quietStart – $quietEnd · $quietDays'),
          trailing: const Icon(Icons.chevron_right),
          onTap: _busy ? null : _pickQuietHours,
        ),
      const Divider(),
      _SectionHeader('Priority'),
      SwitchListTile(
        title: const Text('Higher priority for favourites'),
        subtitle: favouriteCount == 0
            ? const Text(
                'Messages from people you mark as close friends get a priority bump')
            : Text('$favouriteCount close friends get priority alerts'),
        secondary: const Icon(Icons.star_outline),
        value: favouriteCount > 0,
        onChanged: _busy
            ? null
            : (v) => _openCloseFriends(),
      ),
      const Divider(),
      _SectionHeader('Per conversation'),
      ListTile(
        title: const Text('Mute a chat or group'),
        subtitle: const Text(
            'Long-press a chat in the list, or use the chat header menu'),
        trailing: const Icon(Icons.chevron_right),
        onTap: _busy ? null : () => context.go('/conversations'),
      ),
    ];
  }

  Future<void> _openCloseFriends() async {
    if (context.canPop()) return;
    context.go('/settings/close-friends');
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
      child: Text(
        label.toUpperCase(),
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.primary,
          letterSpacing: 0.8,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
