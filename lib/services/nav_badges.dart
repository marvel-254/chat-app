import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Presence;

import '../models/group.dart';
import '../models/profile.dart';
import 'groups.dart';
import 'supabase.dart';

/// Per-destination badge counts for the primary navigation.
@immutable
class NavBadgeData {
  const NavBadgeData({
    this.unreadChats = 0,
    this.missedCalls = 0,
    this.pendingGroupInvites = 0,
    this.unreadNotifications = 0,
  });

  /// Total unread messages across every conversation.
  final int unreadChats;

  /// Unseen missed calls (aggregated per-conversation missed-call counts).
  final int missedCalls;

  /// Pending group invitations awaiting a response.
  final int pendingGroupInvites;

  /// Total unread notifications in the notification center.
  final int unreadNotifications;

  static const zero = NavBadgeData();

  @override
  bool operator ==(Object other) =>
      other is NavBadgeData &&
      other.unreadChats == unreadChats &&
      other.missedCalls == missedCalls &&
      other.pendingGroupInvites == pendingGroupInvites &&
      other.unreadNotifications == unreadNotifications;

  @override
  int get hashCode => Object.hash(unreadChats, missedCalls, pendingGroupInvites, unreadNotifications);
}

/// Streams the real unread state that feeds the dock's animated badges.
///
/// Reuses the app's existing live streams — one [Supa.watchConversations]
/// subscription produces both the chats and calls badges, plus
/// [Groups.watchPendingInvites] for groups. No extra polling, no new
/// backend surface, and every listener shares one subscription set.
class NavBadges extends ChangeNotifier {
  NavBadges._({
    Stream<List<Conversation>> Function()? conversations,
    Stream<List<GroupInvite>> Function()? invites,
  })  : _conversationsSource =
            conversations ??
            (() {
              try {
                // Touch the client eagerly: the Supa streams throw inside
                // their onListen callbacks when Supabase is not yet
                // initialized (widget tests, pre-bootstrap), so this guard
                // must run before the stream is constructed.
                Supa.client;
                return Supa.watchConversations();
              } catch (_) {
                return const Stream.empty();
              }
            }),
        _invitesSource =
            invites ??
            (() {
              try {
                Supa.client;
                return Groups.watchPendingInvites();
              } catch (_) {
                return const Stream.empty();
              }
            });

  static final NavBadges instance = NavBadges._();

  /// Test-only factory: injects fake streams so badge aggregation can be
  /// verified without a Supabase client.
  factory NavBadges.forStreams({
    Stream<List<Conversation>>? conversations,
    Stream<List<GroupInvite>>? invites,
  }) =>
      NavBadges._(
        conversations:
            conversations != null ? () => conversations : null,
        invites: invites != null ? () => invites : null,
      );

  final Stream<List<Conversation>> Function() _conversationsSource;
  final Stream<List<GroupInvite>> Function() _invitesSource;

  NavBadgeData _data = NavBadgeData.zero;
  NavBadgeData get data => _data;

  StreamSubscription<List<Conversation>>? _convSub;
  StreamSubscription<List<GroupInvite>>? _invitesSub;
  StreamSubscription<AuthState>? _authSub;
  bool _started = false;

  /// Idempotent start; safe to call from app bootstrap or lazily from the
  /// dock. Authentication state is observed so badges reset on sign-out and
  /// resume on sign-in.
  void start() {
    if (_started) return;
    _started = true;
    try {
      _authSub = Supa.authStateChanges.listen((state) {
        if (state.event == AuthChangeEvent.signedOut ||
            Supa.currentUser == null) {
          _update(NavBadgeData.zero);
        }
      });
    } catch (_) {
      // Supabase not initialized (widget tests / pre-bootstrap): auth resets
      // stay disabled and badges simply remain at their current values.
    }
    _convSub = _conversationsSource().listen(
      (conversations) {
        var unread = 0;
        var missed = 0;
        for (final c in conversations) {
          unread += c.unreadCount;
          missed += c.missedCallCount;
        }
        _update(NavBadgeData(
          unreadChats: unread,
          missedCalls: missed,
          pendingGroupInvites: _data.pendingGroupInvites,
        ));
      },
      // Streams can emit transient errors while offline; keep last state.
      onError: (_) {},
    );
    _invitesSub = _invitesSource().listen(
      (invites) => _update(NavBadgeData(
        unreadChats: _data.unreadChats,
        missedCalls: _data.missedCalls,
        pendingGroupInvites: invites.length,
      )),
      onError: (_) {},
    );
  }

  /// Test/screenshot hook: forces badge values without a backend.
  @visibleForTesting
  void debugSet(NavBadgeData data) => _update(data);

  void _update(NavBadgeData next) {
    if (next == _data) return;
    _data = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _convSub?.cancel();
    _invitesSub?.cancel();
    _authSub?.cancel();
    _started = false;
    _data = NavBadgeData.zero;
    super.dispose();
  }
}
