import 'dart:math';

import '../models/music_track.dart';

enum MusicRepeatMode { off, all, one }

/// Pure playback queue. Kept separate from the audio plugin so ordering,
/// repeat and shuffle behaviour can be unit tested without a media player.
class MusicQueue {
  MusicQueue({Random? random}) : _random = random ?? Random();

  final Random _random;
  List<MusicTrack> _tracks = <MusicTrack>[];
  int _index = -1;
  bool _shuffle = false;
  MusicRepeatMode _repeat = MusicRepeatMode.off;

  List<MusicTrack> get tracks => List<MusicTrack>.unmodifiable(_tracks);
  int get index => _index;
  MusicTrack? get current =>
      _index >= 0 && _index < _tracks.length ? _tracks[_index] : null;
  List<MusicTrack> get upcoming => _index < 0
      ? const <MusicTrack>[]
      : List<MusicTrack>.unmodifiable(_tracks.skip(_index + 1));
  bool get shuffle => _shuffle;
  MusicRepeatMode get repeat => _repeat;

  void setTracks(List<MusicTrack> tracks, {int initialIndex = 0}) {
    _tracks = List<MusicTrack>.from(tracks);
    _index = _tracks.isEmpty
        ? -1
        : initialIndex.clamp(0, _tracks.length - 1);
  }

  void setShuffle(bool enabled) => _shuffle = enabled;

  void setRepeat(MusicRepeatMode mode) => _repeat = mode;

  int indexOf(String trackId) =>
      _tracks.indexWhere((track) => track.providerQualifiedId == trackId);

  bool select(String trackId) {
    final position = indexOf(trackId);
    if (position < 0) return false;
    _index = position;
    return true;
  }

  bool addNext(MusicTrack track) {
    if (_tracks.isEmpty) {
      _tracks = <MusicTrack>[track];
      _index = 0;
      return true;
    }
    _tracks.insert(_index + 1, track);
    if (_index < 0) _index = 0;
    return true;
  }

  MusicTrack? next() {
    if (_tracks.isEmpty) return null;
    if (_repeat == MusicRepeatMode.one && _index >= 0) return _tracks[_index];
    if (_index < 0) {
      _index = 0;
      return _tracks.first;
    }
    if (_shuffle && _tracks.length > 1) {
      var candidate = _index;
      while (candidate == _index) {
        candidate = _random.nextInt(_tracks.length);
      }
      _index = candidate;
      return _tracks[_index];
    }
    if (_index + 1 < _tracks.length) {
      _index++;
      return _tracks[_index];
    }
    if (_repeat == MusicRepeatMode.all) {
      _index = 0;
      return _tracks.first;
    }
    return null;
  }

  /// Moves to the previous track. At the first track it stays there; the
  /// controller treats that as "restart current track".
  MusicTrack? previous() {
    if (_tracks.isEmpty) return null;
    if (_index > 1) {
      _index--;
      return _tracks[_index];
    }
    if (_index == 1) {
      _index = 0;
      return _tracks.first;
    }
    if (_repeat == MusicRepeatMode.all && _tracks.length > 1) {
      _index = _tracks.length - 1;
      return _tracks[_index];
    }
    _index = 0;
    return _tracks.first;
  }
}
