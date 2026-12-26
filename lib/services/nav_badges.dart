import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Presence;

import '../models/group.dart';
import '../models/profile.dart';
import 'groups.dart';
import 'notification_events.dart';
import 'supabase.dart';

/// Per-destination badge counts for the primary navigation.
@immutable
class NavBadgeData {
  const NavBadgeData({this.unreadChats = 0, this.missedCalls = 0,
    this.pendingGroupInvites = 0, this.unreadNotifications = 0});

  final int unreadChats;
  final int missedCalls;
  final int pendingGroupInvites;
  final int unreadNotifications;

  static const zero = NavBadgeData();

  @override
  bool operator ==(Object other) => other is NavBadgeData &&
      other.unreadChats == unreadChats && other.missedCalls == missedCalls &&
      other.pendingGroupInvites == pendingGroupInvites &&
      other.unreadNotifications == unreadNotifications;

  @override
  int get hashCode => Object.hash(unreadChats, missedCalls, pendingGroupInvites, unreadNotifications);
}

/// Shared live badge aggregation: one subscription set for dock, sidebar and
/// notification action. The backend surfaces are existing ones only.
class NavBadges extends ChangeNotifier {
  NavBadges._({Stream<List<Conversation>> Function()? conversations,
    Stream<List<GroupInvite>> Function()? invites, Stream<int> Function()? notifications})
      : _conversationsSource = conversations ?? (() {
          try { Supa.client; return Supa.watchConversations(); }
          catch (_) { return const Stream.empty(); }
        }),
        _invitesSource = invites ?? (() {
          try { Supa.client; return Groups.watchPendingInvites(); }
          catch (_) { return const Stream.empty(); }
        }),
        _notificationSource = notifications ?? NotificationEventsService.watchUnreadCount;

  static final NavBadges instance = NavBadges._();

  /// Inject fake streams for tests without a Supabase client.
  factory NavBadges.forStreams({Stream<List<Conversation>>? conversations,
    Stream<List<GroupInvite>>? invites, Stream<int>? notifications}) => NavBadges._(
      conversations: conversations != null ? () => conversations : null,
      invites: invites != null ? () => invites : null,
      notifications: notifications != null ? () => notifications : null,
    );

  final Stream<List<Conversation>> Function() _conversationsSource;
  final Stream<List<GroupInvite>> Function() _invitesSource;
  final Stream<int> Function() _notificationSource;

  NavBadgeData _data = NavBadgeData.zero;
  NavBadgeData get data => _data;

  StreamSubscription<List<Conversation>>? _convSub;
  StreamSubscription<List<GroupInvite>>? _invitesSub;
  StreamSubscription<int>? _notificationSub;
  StreamSubscription<AuthState>? _authSub;
  bool _started = false;
  int _notificationGeneration = 0;

  void start() {
    if (_started) return;
    _started = true;
    try {
      _authSub = Supa.authStateChanges.listen((state) {
        if (state.event == AuthChangeEvent.signedOut || Supa.currentUser == null) {
          _notificationGeneration++;
          _update(NavBadgeData.zero);
          _notificationSub?.cancel();
          _notificationSub = null;
        } else if (state.event == AuthChangeEvent.signedIn ||
            state.event == AuthChangeEvent.initialSession) {
          _bindNotifications();
        }
      });
    } catch (_) {
      // Supabase is absent in widget tests and before bootstrap.
    }
    _convSub = _conversationsSource().listen((conversations) {
      var unread = 0;
      var missed = 0;
      for (final c in conversations) {
        unread += c.unreadCount;
        missed += c.missedCallCount;
      }
      _update(NavBadgeData(unreadChats: unread, missedCalls: missed,
        pendingGroupInvites: _data.pendingGroupInvites,
        unreadNotifications: _data.unreadNotifications));
    }, onError: (_) {});
    _invitesSub = _invitesSource().listen((invites) => _update(NavBadgeData(
      unreadChats: _data.unreadChats, missedCalls: _data.missedCalls,
      pendingGroupInvites: invites.length, unreadNotifications: _data.unreadNotifications)),
      onError: (_) {});
    _bindNotifications();
  }

  void _bindNotifications() {
    final generation = ++_notificationGeneration;
    _notificationSub?.cancel();
    _notificationSub = _notificationSource().listen((count) {
      if (generation == _notificationGeneration) _setNotificationCount(count);
    }, onError: (_) {});
  }

  void _setNotificationCount(int count) => _update(NavBadgeData(
    unreadChats: _data.unreadChats, missedCalls: _data.missedCalls,
    pendingGroupInvites: _data.pendingGroupInvites, unreadNotifications: count));

  Future<void> refreshNotifications() async {
    final generation = _notificationGeneration;
    final count = await NotificationEventsService.unreadCount();
    if (count != null && generation == _notificationGeneration) _setNotificationCount(count);
  }

  @visibleForTesting
  void debugSet(NavBadgeData data) => _update(data);

  void _update(NavBadgeData next) {
    if (next == _data) return;
    _data = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _notificationGeneration++;
    _convSub?.cancel();
    _invitesSub?.cancel();
    _notificationSub?.cancel();
    _authSub?.cancel();
    _started = false;
    _data = NavBadgeData.zero;
    super.dispose();
  }
}
