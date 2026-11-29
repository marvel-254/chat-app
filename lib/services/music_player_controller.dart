import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import '../models/music_track.dart';
import 'music_queue.dart';

/// App-wide playback owner. The player lives outside individual screens so
/// navigation never kills the current track. Provider stream URLs are used at
/// play time only and are never persisted by Bro.
class MusicPlayerController {
  MusicPlayerController({
    AudioPlayer? player,
    MusicQueue? queue,
    this.trackRefresher,
  })  : _player = player ?? AudioPlayer(),
        _queue = queue ?? MusicQueue() {
    _subscriptions.add(
      _player.onPlayerStateChanged.listen((value) => state.value = value),
    );
    _subscriptions.add(
      _player.onPositionChanged.listen((value) => position.value = value),
    );
    _subscriptions.add(
      _player.onDurationChanged.listen((value) => duration.value = value),
    );
    _subscriptions.add(
      _player.onPlayerComplete.listen((_) => unawaited(next())),
    );
  }

  static final MusicPlayerController instance = MusicPlayerController();

  /// Set by the Music screen so a failed signed Audius URL can be refreshed
  /// through the Edge Function instead of leaving the player dead.
  Future<MusicTrack?> Function(String trackId)? trackRefresher;

  String? _refreshAttemptedFor;

  final AudioPlayer _player;
  final MusicQueue _queue;
  final List<StreamSubscription<dynamic>> _subscriptions =
      <StreamSubscription<dynamic>>[];

  final ValueNotifier<MusicTrack?> current = ValueNotifier<MusicTrack?>(null);
  final ValueNotifier<PlayerState> state =
      ValueNotifier<PlayerState>(PlayerState.stopped);
  final ValueNotifier<Duration> position =
      ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<Duration> duration =
      ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<List<MusicTrack>> queue =
      ValueNotifier<List<MusicTrack>>(const <MusicTrack>[]);
  final ValueNotifier<bool> shuffle = ValueNotifier<bool>(false);
  final ValueNotifier<MusicRepeatMode> repeat =
      ValueNotifier<MusicRepeatMode>(MusicRepeatMode.off);
  final ValueNotifier<String?> error = ValueNotifier<String?>(null);

  List<MusicTrack> get upcoming => _queue.upcoming;

  void _publishQueue() => queue.value = _queue.tracks;

  Future<void> play(MusicTrack track, {List<MusicTrack>? tracks}) async {
    if (tracks != null) {
      _queue.setTracks(tracks);
      _queue.select(track.id);
      _publishQueue();
    } else if (_queue.indexOf(track.id) < 0) {
      _queue.addNext(track);
      _publishQueue();
    } else if (_queue.current?.id != track.id) {
      _queue.select(track.id);
    }

    _refreshAttemptedFor = null;
    final selected = _queue.current;
    if (selected == null) return;
    if (!selected.canStream) {
      error.value = 'This track is not available to stream';
      return;
    }
    if (current.value?.id == selected.id &&
        state.value == PlayerState.playing) {
      return;
    }
    if (current.value?.id == selected.id &&
        state.value == PlayerState.paused) {
      await _resume();
      return;
    }
    await _start(selected);
  }

  Future<void> _start(
    MusicTrack track, {
    bool skipRefresh = false,
  }) async {
    current.value = track;
    position.value = Duration.zero;
    duration.value = Duration.zero;
    error.value = null;
    try {
      await _player.play(UrlSource(track.streamUrl!));
    } catch (_) {
      final refreshed = skipRefresh
          ? false
          : await _retryWithFreshUrl(track);
      if (!refreshed) error.value = 'Could not play this track';
    }
  }

  /// Audius stream URLs are signed and expire. Retry once with a fresh URL
  /// from the provider before surfacing the failure to the user.
  Future<bool> _retryWithFreshUrl(MusicTrack track) async {
    final refresher = trackRefresher;
    if (refresher == null || _refreshAttemptedFor == track.id) return false;
    _refreshAttemptedFor = track.id;
    try {
      final fresh = await refresher(track.id);
      if (fresh == null || !fresh.canStream) return false;
      if (fresh.streamUrl == track.streamUrl) return false;
      _replaceTrack(track.id, fresh);
      await _start(fresh, skipRefresh: true);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _replaceTrack(String trackId, MusicTrack fresh) {
    final position = _queue.indexOf(trackId);
    if (position >= 0) {
      final tracks = _queue.tracks.toList();
      tracks[position] = fresh;
      _queue.setTracks(tracks, initialIndex: _queue.index);
      _publishQueue();
    }
    if (current.value?.id == trackId) current.value = fresh;
  }

  Future<void> _resume() async {
    try {
      if (state.value == PlayerState.paused) {
        await _player.resume();
      } else {
        await _player.play(UrlSource(current.value!.streamUrl!));
      }
    } catch (_) {
      error.value = 'Could not resume this track';
    }
  }

  Future<void> togglePlay() async {
    final track = current.value;
    if (track == null) return;
    if (state.value == PlayerState.playing) {
      await _player.pause();
    } else {
      await play(track);
    }
  }

  Future<void> stop() async {
    await _player.stop();
    state.value = PlayerState.stopped;
    position.value = Duration.zero;
    error.value = null;
  }

  Future<void> next() async {
    _refreshAttemptedFor = null;
    final track = _queue.next();
    if (track == null) {
      await stop();
      return;
    }
    await _start(track);
  }

  Future<void> previous() async {
    _refreshAttemptedFor = null;
    if (position.value > const Duration(seconds: 3)) {
      await _player.seek(Duration.zero);
      return;
    }
    final track = _queue.previous();
    if (track == null) {
      await _player.seek(Duration.zero);
      return;
    }
    await _start(track);
  }

  Future<void> seek(Duration value) async {
    await _player.seek(value);
    position.value = value;
  }

  void playNext(MusicTrack track) {
    _queue.addNext(track);
    _publishQueue();
  }

  void toggleShuffle() {
    _queue.setShuffle(!_queue.shuffle);
    shuffle.value = _queue.shuffle;
  }

  void cycleRepeat() {
    const modes = MusicRepeatMode.values;
    final nextMode = modes[(modes.indexOf(_queue.repeat) + 1) % modes.length];
    _queue.setRepeat(nextMode);
    repeat.value = nextMode;
  }

  /// Calls need exclusive audio focus. Music resumes only on user action.
  Future<void> pauseForCall() async {
    if (state.value == PlayerState.playing) await _player.pause();
  }

  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    current.dispose();
    state.dispose();
    position.dispose();
    duration.dispose();
    queue.dispose();
    shuffle.dispose();
    repeat.dispose();
    error.dispose();
    unawaited(_player.dispose());
  }
}
