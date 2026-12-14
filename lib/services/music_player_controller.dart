import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart'; // for PlatformException

import '../models/music_track.dart';
import 'music_queue.dart';
import 'providers/music_stream_proxy.dart';

/// App-wide playback owner. Stream URLs fetched on-demand via proxy.
class MusicPlayerController {
  MusicPlayerController({
    AudioPlayer? player,
    MusicQueue? queue,
  })  : _player = player ?? AudioPlayer(),
        _queue = queue ?? MusicQueue(),
        _streamProxy = MusicStreamProxy() {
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

  final AudioPlayer _player;
  final MusicQueue _queue;
  final MusicStreamProxy _streamProxy;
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

  int _playGeneration = 0;

  List<MusicTrack> get upcoming => _queue.upcoming;

  void _publishQueue() => queue.value = _queue.tracks;

  Future<void> play(MusicTrack track, {List<MusicTrack>? tracks}) async {
    if (tracks != null) {
      _queue.setTracks(tracks);
      _queue.select(track.providerQualifiedId);
      _publishQueue();
    } else if (_queue.indexOf(track.providerQualifiedId) < 0) {
      _queue.addNext(track);
      _publishQueue();
    } else if (_queue.current?.providerQualifiedId != track.providerQualifiedId) {
      _queue.select(track.providerQualifiedId);
    }

    final selected = _queue.current;
    if (selected == null) return;
    if (!selected.canStream) {
      error.value = 'This track is not available to stream';
      return;
    }
    if (current.value?.providerQualifiedId == selected.providerQualifiedId &&
        state.value == PlayerState.playing) {
      return;
    }
    if (current.value?.providerQualifiedId == selected.providerQualifiedId &&
        state.value == PlayerState.paused) {
      await _resume();
      return;
    }
    await _start(selected);
  }

  Future<void> _start(MusicTrack track) async {
    final generation = ++_playGeneration;
    current.value = track;
    position.value = Duration.zero;
    duration.value = Duration.zero;
    error.value = null;

    // Get stream URL from proxy
    final streamUrl = await _streamProxy.getStreamUrl(
      trackId: track.id,
      provider: track.provider,
    );

    // Ignore stale requests: if another play() started, abort.
    if (generation != _playGeneration) return;

    if (streamUrl == null || streamUrl.isEmpty) {
      error.value = 'Could not get stream URL for this track';
      return;
    }

    try {
      // Validate URL before playing
      final uri = Uri.tryParse(streamUrl);
      if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) {
        if (generation == _playGeneration) {
          error.value = 'Unsupported audio URL';}
        return;
      }
      await _player.play(UrlSource(streamUrl));
    } on PlatformException catch (e) {
      if (generation == _playGeneration) {
        error.value = 'Audio format not supported on this device';
        debugPrint('Music playback failed: $e');
      }
    } catch (_) {
      if (generation == _playGeneration) {
        error.value = 'Could not play this track';
      }
    }
  }

  Future<void> _resume() async {
    final generation = ++_playGeneration;
    final track = current.value;
    if (track == null) return;

    try {
      if (state.value == PlayerState.paused) {
        await _player.resume();
      } else {
        // Get fresh URL on resume
        final streamUrl = await _streamProxy.refreshStreamUrl(
          trackId: track.id,
          provider: track.provider,
        );
        // Ignore stale requests: if another play() started, abort.
        if (generation != _playGeneration) return;
        if (streamUrl != null) {
          await _player.play(UrlSource(streamUrl));
        } else {
          if (generation == _playGeneration) {
            error.value = 'Could not resume this track';
          }
        }
      }
    } catch (_) {
      if (generation == _playGeneration) {
        error.value = 'Could not resume this track';
      }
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
    final track = _queue.next();
    if (track == null) {
      await stop();
      return;
    }
    await _start(track);
  }

  Future<void> previous() async {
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