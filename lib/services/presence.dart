import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/game_profile.dart';

/// Shared last-seen cache so chat list, chat header, and profile agree.
///
/// `record_last_seen` used to run only when the app resumed, so anyone sitting
/// in BRO looked offline after two minutes. We heartbeat while foregrounded
/// and treat a peer as online for [onlineFor] after their last ping.
class Presence {
  Presence._();

  static const onlineFor = Duration(seconds: 60);

  static final epoch = ValueNotifier<int>(0);

  /// Per-user online-state listenables.
  ///
  /// [epoch] is a single global counter: subscribing to it rebuilds *every*
  /// presence widget in the app on any refresh. To avoid that fan-out, callers
  /// that care about one peer should use [watchOnline] instead, which returns a
  /// per-user listenable that only fires when that peer's online state actually
  /// changes. [epoch] is kept (and still updated) for any legacy/global caller.
  static final Map<String, ValueNotifier<bool>> _online = {};
  static final Map<String, ValueNotifier<bool>> _gamePlaying = {};
  /// Per-peer "presence changed" counters (online state, last-seen, hidden).
  /// Used by widgets that render a text label derived from last-seen.
  static final Map<String, ValueNotifier<int>> _peerVersion = {};

  /// A tiny immutable false listenable so "no user" never allocates.
  static final _immutableFalse = _ImmutableFalseListenables();

  /// Returns a listenable that emits [bool] for [userId]'s online state.
  ///
  /// The returned notifier is cached per user and is owned by [Presence]; it
  /// must not be disposed by the caller. When [userId] is null/absent the
  /// immutable false listenable is returned.
  static ValueListenable<bool> watchOnline(String? userId) {
    if (userId == null || userId.isEmpty) return _immutableFalse;
    return _online.putIfAbsent(
      userId,
      () => ValueNotifier<bool>(isOnline(userId)),
    );
  }

  /// Returns a listenable for whether [userId] is currently playing a game.
  static ValueListenable<bool> watchGamePlaying(String? userId) {
    if (userId == null || userId.isEmpty) return _immutableFalse;
    return _gamePlaying.putIfAbsent(
      userId,
      () => ValueNotifier<bool>(game(userId)?.isVisible ?? false),
    );
  }

  /// Pushes the computed online state for [id] into its per-user listenable.
  /// No-op (and no rebuild) when the value is unchanged.
  static void _setOnline(String id, bool value) {
    if (_hidden.contains(id)) value = false;
    final notifier = _online.putIfAbsent(id, () => ValueNotifier<bool>(false));
    if (notifier.value != value) notifier.value = value;
  }

  /// Returns a listenable that fires whenever [userId]'s own presence data
  /// (online state or last-seen) changes. Widgets that render derived text
  /// should use this instead of the global [epoch].
  static ValueListenable<int> watchPeerVersion(String? userId) {
    if (userId == null || userId.isEmpty) {
      return _constZeroVersion;
    }
    return _peerVersion.putIfAbsent(
      userId,
      () => ValueNotifier<int>(0),
    );
  }

  static final _constZeroVersion =
      _ImmutableIntListenables();

  static Timer? _heartbeat;
  static Timer? _poll;
  static RealtimeChannel? _realtime;
  static bool _foreground = true;
  static Set<String> _listPeers = {};
  static final Set<String> _focus = {};
  static final Map<String, DateTime?> _lastSeen = {};
  static final Map<String, GamePresence> _games = {};
  static final Set<String> _hidden = {};

  static Set<String> get _watched => {..._listPeers, ..._focus};

  static void bind() {
    _foreground = true;
    startHeartbeat();
  }

  static void unbind() {
    _heartbeat?.cancel();
    _poll?.cancel();
    _heartbeat = null;
    _poll = null;
    _teardownRealtime();
    _listPeers = {};
    _focus.clear();
    // Preserve _lastSeen, _games and _hidden so presence survives auth rebind.
  }

  static void resume() {
    _foreground = true;
    startHeartbeat();
    unawaited(refresh());
  }

  static void pause() {
    _foreground = false;
    _heartbeat?.cancel();
    _heartbeat = null;
  }

  static Future<void> _ping() async {
    final client = Supabase.instance.client;
    if (client.auth.currentUser == null) return;
    try {
      await client.rpc('record_last_seen');
    } catch (e) {
      debugPrint('Presence._ping failed: $e');
    }
  }

  static void startHeartbeat() {
    if (Supabase.instance.client.auth.currentUser == null) return;
    unawaited(_ping());
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(const Duration(seconds: 20), (_) {
      if (_foreground) unawaited(_ping());
    });
  }

  static void setListPeers(Iterable<String?> ids) {
    final next = ids.whereType<String>().where((id) => id.isNotEmpty).toSet();
    if (setEquals(next, _listPeers)) {
      _ensurePoll();
      return;
    }
    _listPeers = next;
    _ensurePoll();
    unawaited(refresh());
  }

  static void focus(String? id) {
    if (id == null || id.isEmpty) return;
    if (_focus.add(id)) {
      _ensurePoll();
      unawaited(refresh());
    }
  }

  static void unfocus(String? id) {
    if (id == null) return;
    _focus.remove(id);
    _ensurePoll();
  }

  static bool isOnline(String? userId) {
    if (userId == null || _hidden.contains(userId)) return false;
    final at = _lastSeen[userId];
    if (at == null) return false;
    return DateTime.now().difference(at) < onlineFor;
  }

  static String? label(String? userId) {
    if (userId == null || _hidden.contains(userId)) return null;
    final at = _lastSeen[userId];
    if (at == null) return null;
    return formatPresenceLabel(at, onlineFor: onlineFor);
  }

  /// Game presence for watched peers, or null when they are not showing one.
  static GamePresence? game(String? userId) {
    if (userId == null || userId.isEmpty) return null;
    return _games[userId];
  }

  /// Best-effort game presence for the watched peers.
  ///
  /// Deliberately separate from [refresh]: a deployment that has not applied
  /// the gaming migration yet (undefined columns) must not take last-seen
  /// presence down with it.
  static Future<void> _refreshGames(List<String> ids) async {
    if (ids.isEmpty) return;
    try {
      final rows = await Supabase.instance.client
          .from('visible_profiles')
          .select('id,game_platform,game_username,game_status')
          .filter('id', 'in', ids);
      final fetchedIds = <String>{};
      for (final row in rows as List) {
        final id = row['id'] as String;
        fetchedIds.add(id);
        final presence = GamePresence(
          platform: row['game_platform'] as String?,
          username: row['game_username'] as String?,
          status: row['game_status'] as String?,
        );
        if (presence.isVisible) {
          _games[id] = presence;
        } else {
          _games.remove(id);
        }
      }
      for (final id in ids) {
        if (!fetchedIds.contains(id)) _games.remove(id);
      }
    } catch (e) {
      debugPrint('Presence._refreshGames failed: $e');
    }
  }

  static Future<void> refresh() async {
    final ids = _watched.toList();
    if (ids.isEmpty) return;
    try {
      final rows = await Supabase.instance.client
          .from('visible_profiles')
          .select('id,last_seen_at,status_visibility')
          .filter('id', 'in', ids);
      final fetchedIds = <String>{};
      _hidden.removeWhere((id) => ids.contains(id));
      final changed = <String>{};
      for (final row in rows as List) {
        final id = row['id'] as String;
        fetchedIds.add(id);
        final vis = row['status_visibility'] as String? ?? 'everyone';
        if (vis == 'nobody') {
          _hidden.add(id);
          _lastSeen[id] = null;
          changed.add(id);
          continue;
        }
        final raw = row['last_seen_at'] as String?;
        final next = raw == null ? null : DateTime.parse(raw).toLocal();
        if (_lastSeen[id] != next) {
          _lastSeen[id] = next;
          changed.add(id);
        }
      }
      // Clear stale entries for peers no longer in the result set.
      for (final id in ids) {
        if (!fetchedIds.contains(id)) {
          _lastSeen.remove(id);
          _hidden.remove(id);
          changed.add(id);
        }
      }
      await _refreshGames(ids);
      epoch.value++;
      // Mirror state into per-user listenables. Only peers whose data actually
      // changed emit, so unrelated rows stay untouched.
      for (final id in ids) {
        _setOnline(id, isOnline(id));
        if (changed.contains(id)) {
          _peerVersion.putIfAbsent(id, () => ValueNotifier<int>(0)).value++;
        }
      }
    } catch (e) {
      debugPrint('Presence.refresh failed: $e');
    }
  }

  static void _ensurePoll() {
    if (_watched.isEmpty) {
      _poll?.cancel();
      _poll = null;
      _teardownRealtime();
      return;
    }
    _poll ??= Timer.periodic(
        const Duration(seconds: 12), (_) => unawaited(refresh()));
    _ensureRealtime();
  }

  /// Realtime game presence. The 12s poll stays as a fallback in case the
  /// publication is missing on an older deployment or the socket drops.
  static void _ensureRealtime() {
    if (_realtime != null) return;
    final client = Supabase.instance.client;
    if (client.auth.currentUser == null) return;
    try {
      _realtime = client
          .channel('bro-game-presence')
          .onPostgresChanges(
            event: PostgresChangeEvent.update,
            schema: 'public',
            table: 'profiles',
            callback: (_) => unawaited(_reloadWatchedGames()),
          )
          .subscribe();
    } catch (e) {
      debugPrint('Presence realtime setup failed: $e');
      _realtime = null;
    }
  }

  static void _teardownRealtime() {
    final channel = _realtime;
    if (channel == null) return;
    _realtime = null;
    try {
      unawaited(Supabase.instance.client.removeChannel(channel));
    } catch (_) {}
  }

  /// Only re-fetch game fields on a realtime event, without touching the
  /// last-seen cache (that has its own cadence and privacy rules).
  static Future<void> _reloadWatchedGames() async {
    final ids = _watched.toList();
    if (ids.isEmpty) return;
    await _refreshGames(ids);
    epoch.value++;
    final changed = <String>{};
    for (final id in ids) {
      _setOnline(id, isOnline(id));
      final playing = game(id)?.isVisible ?? false;
      final notifier = _gamePlaying.putIfAbsent(
        id,
        () => ValueNotifier<bool>(playing),
      );
      if (notifier.value != playing) notifier.value = playing;
      // A realtime game update is also a presence change for the status line.
      changed.add(id);
    }
    for (final id in changed) {
      _peerVersion.putIfAbsent(id, () => ValueNotifier<int>(0)).value++;
    }
  }
}

/// A listenable that is always `0` and never notifies, shared for null users.
class _ImmutableIntListenables implements ValueListenable<int> {
  const _ImmutableIntListenables();

  @override
  int get value => 0;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

/// A listenable that is always `false` and never notifies, shared so that
/// "no user" / "no game" paths allocate nothing per build.
class _ImmutableFalseListenables implements ValueListenable<bool> {
  const _ImmutableFalseListenables();

  @override
  bool get value => false;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

/// Human-readable last-seen line. 'online' if [lastSeen] is within [onlineFor].
String formatPresenceLabel(
  DateTime lastSeen, {
  DateTime? now,
  Duration onlineFor = Presence.onlineFor,
}) {
  final diff = (now ?? DateTime.now()).difference(lastSeen);
  if (diff < onlineFor) return 'online';
  if (diff.inMinutes < 1) return 'last seen just now';
  if (diff.inMinutes < 60) return 'last seen ${diff.inMinutes}m ago';
  final local = lastSeen.toLocal();
  final clock = now ?? DateTime.now();
  if (diff.inHours < 24 && local.day == clock.day) {
    final h =
        local.hour == 0 ? 12 : (local.hour > 12 ? local.hour - 12 : local.hour);
    final m = local.minute.toString().padLeft(2, '0');
    final ap = local.hour >= 12 ? 'PM' : 'AM';
    return 'last seen today at $h:$m $ap';
  }
  if (diff.inDays == 1 ||
      (clock.day - local.day == 1 && clock.difference(local).inHours < 36)) {
    return 'last seen yesterday';
  }
  if (diff.inDays < 7) return 'last seen ${diff.inDays} days ago';
  return 'last seen ${local.day}/${local.month}/${local.year}';
}
