import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../models/music_track.dart';
import '../services/providers/music_repository.dart';
import '../services/supabase.dart';
import '../theme/app_colors.dart';

/// Audius-backed music catalogue. Stream URLs come from the provider at play
/// time and are never persisted by Bro.
class BroMusicScreen extends StatefulWidget {
  const BroMusicScreen({super.key});

  @override
  State<BroMusicScreen> createState() => _BroMusicScreenState();
}

class _BroMusicScreenState extends State<BroMusicScreen> {
  final MusicRepository _repo = MusicRepository();
  final AudioPlayer _player = AudioPlayer();
  final TextEditingController _searchController = TextEditingController();
  final List<StreamSubscription<dynamic>> _subscriptions =
      <StreamSubscription<dynamic>>[];

  List<MusicTrack> _tracks = <MusicTrack>[];
  Set<String> _favorites = <String>{};
  MusicTrack? _current;
  PlayerState _state = PlayerState.stopped;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _searching = false;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _subscriptions.add(
      _player.onPlayerStateChanged.listen((state) {
        if (mounted) setState(() => _state = state);
      }),
    );
    _subscriptions.add(
      _player.onPositionChanged.listen((position) {
        if (mounted) setState(() => _position = position);
      }),
    );
    _subscriptions.add(
      _player.onDurationChanged.listen((duration) {
        if (mounted) setState(() => _duration = duration);
      }),
    );
    _subscriptions.add(
      _player.onPlayerComplete.listen((_) {
        if (!mounted) return;
        setState(() {
          _state = PlayerState.completed;
          _position = Duration.zero;
        });
      }),
    );
    _loadFavorites();
    _load();
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _searchController.dispose();
    unawaited(_player.dispose());
    super.dispose();
  }

  String? get _userId => Supa.currentUser?.id;

  Future<void> _loadFavorites() async {
    final userId = _userId;
    if (userId == null) return;
    try {
      final ids = await Supa.getFavoriteTrackIds(userId: userId);
      if (mounted) setState(() => _favorites = ids);
    } catch (_) {
      // Favorites are optional and must not block the catalogue.
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final query = _searchController.text.trim();
      final page = query.isEmpty && !_searching
          ? await _repo.trending()
          : await _repo.search(query: query);
      if (!mounted) return;
      setState(() {
        _tracks = page.tracks;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Could not load tracks: $e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _toggleFavorite(MusicTrack track) async {
    final userId = _userId;
    if (userId == null) return;
    final wasFavorite = _favorites.contains(track.id);
    setState(() {
      _favorites = wasFavorite
          ? _favorites.where((id) => id != track.id).toSet()
          : <String>{..._favorites, track.id};
    });
    try {
      if (wasFavorite) {
        await Supa.removeFavoriteTrack(userId: userId, trackId: track.id);
      } else {
        await Supa.addFavoriteTrack(
          userId: userId,
          trackId: track.id,
          title: track.title,
          artistName: track.artistName,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _favorites = wasFavorite
            ? <String>{..._favorites, track.id}
            : _favorites.where((id) => id != track.id).toSet();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update favorites')),
      );
    }
  }

  Future<void> _play(MusicTrack track) async {
    if (!track.canStream) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This track is not available to stream')),
        );
      }
      return;
    }
    try {
      if (_current?.id == track.id) {
        if (_state == PlayerState.playing) {
          await _player.pause();
        } else {
          await _player.play(UrlSource(track.streamUrl!));
        }
        return;
      }
      await _player.play(UrlSource(track.streamUrl!));
      if (mounted) {
        setState(() {
          _current = track;
          _position = Duration.zero;
          _duration = Duration.zero;
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not play this track')),
        );
      }
    }
  }

  Future<void> _stop() async {
    await _player.stop();
    if (mounted) {
      setState(() {
        _state = PlayerState.stopped;
        _position = Duration.zero;
      });
    }
  }

  String _format(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Widget _buildControls() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _searchController,
            onSubmitted: (_) {
              setState(() => _searching = true);
              _load();
            },
            style: const TextStyle(color: P.text),
            decoration: InputDecoration(
              hintText: 'Search tracks and artists',
              hintStyle: const TextStyle(color: P.muted),
              prefixIcon: const Icon(Icons.search, color: P.muted),
              filled: true,
              fillColor: P.surface,
              border: const OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(12)),
                borderSide: BorderSide(color: P.border),
              ),
              enabledBorder: const OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(12)),
                borderSide: BorderSide(color: P.border),
              ),
              focusedBorder: const OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(12)),
                borderSide: BorderSide(color: P.primary),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              ChoiceChip(
                label: const Text('Trending'),
                selected: !_searching,
                onSelected: (_) {
                  setState(() {
                    _searching = false;
                    _searchController.clear();
                  });
                  _load();
                },
                selectedColor: P.primary,
                backgroundColor: P.surface,
                labelStyle:
                    TextStyle(color: !_searching ? P.darkOnAccent : P.text),
                side: const BorderSide(color: P.border),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Search'),
                selected: _searching,
                onSelected: (_) {
                  setState(() => _searching = true);
                  _load();
                },
                selectedColor: P.primary,
                backgroundColor: P.surface,
                labelStyle:
                    TextStyle(color: _searching ? P.darkOnAccent : P.text),
                side: const BorderSide(color: P.border),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildMiniPlayer() {
    final track = _current;
    if (track == null) return const SizedBox.shrink();
    final max = _duration.inMilliseconds.toDouble();
    final progress = max > 0 ? (_position.inMilliseconds / max).clamp(0.0, 1.0) : 0.0;
    return Container(
      decoration: const BoxDecoration(
        color: P.surface,
        border: Border(top: BorderSide(color: P.border)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(
              value: progress,
              color: P.primary,
              backgroundColor: P.surfaceHigh,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _Artwork(url: track.artworkUrl, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: P.text),
                      ),
                      Text(
                        '${track.artistName}  ${_format(_position)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: P.muted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(
                    _state == PlayerState.playing
                        ? Icons.pause_circle_filled
                        : Icons.play_circle_filled,
                    color: P.primary,
                    size: 32,
                  ),
                  onPressed: () => _play(track),
                ),
                IconButton(
                  icon: const Icon(Icons.stop_circle_outlined,
                      color: P.muted, size: 28),
                  onPressed: _stop,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: P.bg,
      appBar: AppBar(
        backgroundColor: P.surface,
        foregroundColor: P.text,
        title: const Text('Music'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            _buildControls(),
            Expanded(
              child: _loading && _tracks.isEmpty
                  ? const Center(
                      child: CircularProgressIndicator(color: P.primary),
                    )
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.error_outline,
                                    color: P.muted, size: 40),
                                const SizedBox(height: 12),
                                Text(
                                  _error!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: P.text),
                                ),
                                const SizedBox(height: 16),
                                OutlinedButton(
                                  onPressed: _load,
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),
                        )
                  : _tracks.isEmpty
                      ? const Center(
                          child: Text(
                            'No playable tracks found',
                            style: TextStyle(color: P.text),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          itemCount: _tracks.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final track = _tracks[index];
                            final playing =
                                _current?.id == track.id &&
                                _state == PlayerState.playing;
                            return Card(
                              color: P.surface,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: const BorderSide(color: P.border),
                              ),
                              child: ListTile(
                                leading: _Artwork(url: track.artworkUrl, size: 48),
                                title: Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: P.text),
                                ),
                                subtitle: Text(
                                  track.artistName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: P.muted),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: Icon(
                                        _favorites.contains(track.id)
                                            ? Icons.favorite
                                            : Icons.favorite_border,
                                        color: _favorites.contains(track.id)
                                            ? P.primary
                                            : P.muted,
                                      ),
                                      onPressed: () => _toggleFavorite(track),
                                    ),
                                    IconButton(
                                      icon: Icon(
                                        playing
                                            ? Icons.pause_circle_outline
                                            : Icons.play_circle_outline,
                                        color: P.primary,
                                      ),
                                      onPressed: () => _play(track),
                                    ),
                                  ],
                                ),
                                onTap: () => _play(track),
                              ),
                            );
                          },
                        ),
            ),
            _buildMiniPlayer(),
          ],
        ),
      ),
    );
  }
}

class _Artwork extends StatelessWidget {
  const _Artwork({required this.url, required this.size});

  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: size,
        height: size,
        child: url == null || url!.isEmpty
            ? Container(
                color: P.surfaceHigh,
                child: const Icon(Icons.music_note, color: P.muted),
              )
            : Image.network(
                url!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  color: P.surfaceHigh,
                  child: const Icon(Icons.music_note, color: P.muted),
                ),
              ),
      ),
    );
  }
}
