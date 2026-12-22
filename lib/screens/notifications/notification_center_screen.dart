import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../services/notification_events.dart';
import '../../services/notification_policy.dart';
import '../../services/supabase.dart';
import '../../ui/errors.dart';
import '../../widgets/responsive_app_shell.dart';

/// Layer 3 — the persistent in-app notification center.
///
/// Surfaces the user's activity history (`bro_notification_events`), which is
/// intentionally decoupled from the transient push-delivery queue: a
/// notification stays in this list even after its push expires or is
/// dismissed. Rows carry only references (conversation/actor ids) — the title
/// is hydrated locally from conversations the app already reads, so message
/// content is never stored or re-fetched here.
class NotificationCenterScreen extends StatefulWidget {
  const NotificationCenterScreen({super.key});

  @override
  State<NotificationCenterScreen> createState() =>
      _NotificationCenterScreenState();
}

class _NotificationCenterScreenState extends State<NotificationCenterScreen> {
  List<NotificationEvent> _events = const [];
  Map<String, String> _conversationTitles = const {};
  bool _loading = true;
  Object? _error;
  bool _loadingMore = false;
  DateTime? _cursor;
  bool _hasMore = false;

  int get _unread =>
      _events.where((e) => e.isUnread).fold(0, (sum, e) => sum + 1);

  @override
  void initState() {
    super.initState();
    unawaited(_load(initial: true));
  }

  Future<void> _load({bool initial = false}) async {
    if (initial) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      setState(() => _loadingMore = false);
    }
    try {
      final events = await NotificationEventsService.load(
        limit: initial ? 50 : 50,
        before: _cursor,
      );
      if (!mounted) return;
      // Hydrate conversation titles for any referenced conversations.
      final referencedIds = events
          .where((e) => e.conversationId != null)
          .map((e) => e.conversationId!)
          .toSet();
      if (referencedIds.isNotEmpty && _conversationTitles.isEmpty) {
        _conversationTitles = await _hydrateTitles(referencedIds);
      }
      setState(() {
        _events = initial ? events : [..._events, ...events];
        _cursor =
            events.isEmpty ? _cursor : events.last.occurredAt.toUtc();
        _hasMore = events.length == 50;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e;
      });
    }
  }

  /// Build a lightweight id -> label map for conversations the center shows.
  /// Falls back gracefully (a UUID) when a conversation is unknown.
  Future<Map<String, String>> _hydrateTitles(
      Set<String> conversationIds) async {
    try {
      final rows = await Supa.client
          .from('conversations')
          .select('id, peer_username, peer_display_name, group_name, is_group')
          .inFilter('id', conversationIds.toList());
      final map = <String, String>{};
      for (final row in (rows as List)) {
        if (row is! Map) continue;
        final id = row['id'] as String;
        if (row['is_group'] as bool? ?? false) {
          map[id] = (row['group_name'] as String?)?.isNotEmpty == true
              ? row['group_name'] as String
              : 'Group';
        } else {
          final name = (row['peer_display_name'] as String?) ??
              (row['peer_username'] as String?) ??
              'Chat';
          map[id] = name;
        }
      }
      return map;
    } catch (_) {
      return const {};
    }
  }

  Future<void> _markAllRead() async {
    await NotificationEventsService.markAllRead();
    await _load(initial: true);
  }

  Future<void> _openEvent(NotificationEvent event) async {
    // Record read state, then navigate.
    await NotificationEventsService.markRead(event.id);
    if (!mounted) return;
    if ((event.kind == 'post_comment' ||
            event.kind == 'post_reply' ||
            event.kind == 'post_reaction') &&
        event.sourceId != null) {
      context.go('/posts/${event.sourceId}');
    } else if (event.conversationId != null) {
      context.go('/chat/${event.conversationId}');
    } else {
      context.go('/recent-calls');
    }
  }

  Future<void> _dismissEvent(NotificationEvent event) async {
    await NotificationEventsService.dismiss(event.id);
    setState(() {
      _events = _events.where((e) => e.id != event.id).toList();
    });
  }

  String _titleFor(NotificationEvent event) {
    if (event.conversationId != null) {
      final title = _conversationTitles[event.conversationId];
      if (title != null) return title;
    }
    return _fallbackLabel(event);
  }

  String _fallbackLabel(NotificationEvent event) {
    if (event.kind == 'post_comment') return 'New comment on your post';
    if (event.kind == 'post_reply') return 'New reply to your comment';
    if (event.kind == 'post_reaction') return 'New reaction on your post';
    return switch (event.category) {
      NotificationCategory.call => 'Call',
      NotificationCategory.mention => 'Mention',
      NotificationCategory.group => 'Group',
      NotificationCategory.social => 'Activity',
      NotificationCategory.dm => 'Message',
    };
  }

  IconData _categoryIcon(NotificationEvent event) {
    return switch (event.category) {
      NotificationCategory.call =>
          event.kind == 'missed_call' ? Icons.call_missed : Icons.call,
      NotificationCategory.mention => Icons.person_search,
      NotificationCategory.group => Icons.groups,
      NotificationCategory.social => Icons.notifications_active,
      NotificationCategory.dm => Icons.chat_bubble,
    };
  }

  String _timeLabel(DateTime utc) {
    final now = DateTime.now().toUtc();
    if (utc.isAfter(now.subtract(const Duration(hours: 12)))) {
      return _clock(utc.toLocal());
    }
    final dayStart = DateTime.utc(utc.year, utc.month, utc.day);
    final todayStart = DateTime.utc(now.year, now.month, now.day);
    final days = todayStart.difference(dayStart).inDays;
    if (days == 1) return 'Yesterday';
    return _clock(utc.toLocal());
  }

  String _clock(DateTime local) {
    final h = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final m = local.minute.toString().padLeft(2, '0');
    final ampm = local.hour < 12 ? 'AM' : 'PM';
    return '$h:$m $ampm';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ResponsiveAppShell(
      title: 'Notifications',
      navIndex: 0,
      showBottomNavigation: false,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go('/conversations');
          }
        },
      ),
      actions: [
        if (_events.isNotEmpty && _unread > 0)
          IconButton(
            icon: const Icon(Icons.done_all),
            tooltip: 'Mark all read',
            onPressed: _markAllRead,
          ),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'Refresh',
          onPressed: () => _load(initial: true),
        ),
      ],
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: _buildBody(theme),
        ),
      ),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_loading) {
      return const Center(child: Padding(
        padding: EdgeInsets.all(40),
        child: CircularProgressIndicator(),
      ));
    }
    if (_error != null && _events.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline,
                  size: 44, color: theme.colorScheme.error),
              const SizedBox(height: 12),
              Text('Could not load your notifications'),
              const SizedBox(height: 8),
              Text(
                friendlyErrorMessage(_error!),
                style: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant, fontSize: 13),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => _load(initial: true),
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
    if (_events.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.notifications_none,
                  size: 56,
                  color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4)),
              const SizedBox(height: 16),
              Text(
                'No notifications yet',
                style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              const Text(
                'Messages, calls, mentions and activity will appear here.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(12),
      physics: const BouncingScrollPhysics(),
      children: [
        for (final event in _events)
          _EventTile(
            event: event,
            title: _titleFor(event),
            icon: _categoryIcon(event),
            time: _timeLabel(event.occurredAt),
            unread: event.isUnread,
            onTap: () => _openEvent(event),
            onDismiss: () => _dismissEvent(event),
          ),        if (_hasMore && !_loadingMore)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: TextButton(
                onPressed: () {
                  setState(() => _loadingMore = true);
                  unawaited(_load());
                },
                child: const Text('Load earlier'),
              ),
            ),
          ),
        if (_loadingMore)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
      ],
    );
  }
}

class _EventTile extends StatelessWidget {
  const _EventTile({
    required this.event,
    required this.title,
    required this.icon,
    required this.time,
    required this.unread,
    required this.onTap,
    required this.onDismiss,
  });

  final NotificationEvent event;
  final String title;
  final IconData icon;
  final String time;
  final bool unread;
  final VoidCallback onTap;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surface = theme.colorScheme.surface;
    final muted = theme.colorScheme.onSurfaceVariant;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 0),
      color: unread ? theme.colorScheme.primary.withValues(alpha: 0.06) : surface,
      elevation: 0,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
            horizontal: 14, vertical: 10),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon,
              color: theme.colorScheme.primary, size: 20),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: unread ? FontWeight.w600 : null),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (event.category == NotificationCategory.call) ...[
              const SizedBox(width: 8),
              Text(
                event.kind == 'missed_call' ? 'missed' : '',
                style: TextStyle(
                    color: event.kind == 'missed_call'
                        ? theme.colorScheme.error
                        : muted,
                    fontSize: 11),
              ),
            ],
          ],
        ),
        subtitle: Row(
          children: [
            Text(event.category.label,
                style: TextStyle(color: muted, fontSize: 12)),
            const SizedBox(width: 6),
            Text('•', style: TextStyle(color: muted)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                time,
                style: TextStyle(color: muted, fontSize: 12),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (unread)
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary,
                  shape: BoxShape.circle,
                ),
              ),
          ],
        ),
        onTap: onTap,
        onLongPress: onDismiss,
      ),
    );
  }
}
