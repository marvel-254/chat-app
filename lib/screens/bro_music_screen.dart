import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../models/music_track.dart';
import '../services/music_player_controller.dart';
import '../services/providers/music_repository.dart';
import '../services/supabase.dart';
import '../theme/app_colors.dart';
import '../ui/music_player.dart';

const _genres = <String>[
  'Electronic',
  'Rock',
  'Hip-Hop/Rap',
  'Afrobeats',
  'Pop',
  'Jazz',
  'R&B/Soul',
  'Dancehall',
  'Gospel',
  'Reggae',
  'Alternative',
];

/// Audius-backed catalogue with a persistent player that survives navigation.
class BroMusicScreen extends StatefulWidget {
  const BroMusicScreen({super.key});

  @override
  State<BroMusicScreen> createState() => _BroMusicScreenState();
}

class _BroMusicScreenState extends State<BroMusicScreen> {
  final MusicRepository _repo = MusicRepository();
  final MusicPlayerController _player = MusicPlayerController.instance;
  final TextEditingController _searchController = TextEditingController();

  List<MusicTrack> _tracks = <MusicTrack>[];
  Set<String> _favorites = <String>{};
  bool _searching = false;
  String? _genre;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _player.trackRefresher = _refreshTrack;
    _loadFavorites();
    _load();
  }

  @override
  void dispose() {
    if (identical(_player.trackRefresher, _refreshTrack)) {
      _player.trackRefresher = null;
    }
    _searchController.dispose();
    super.dispose();
  }

  Future<MusicTrack?> _refreshTrack(String trackId) =>
      _repo.track(trackId: trackId);

  String? get _userId => Supa.currentUser?.id;

  void _goHome() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/conversations');
    }
  }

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
      final page = query.isEmpty
          ? await _repo.trending(genre: _genre)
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

  Future<void> _play(MusicTrack track) =>
      _player.play(track, tracks: _tracks);

  void _selectGenre(String? genre) {
    setState(() {
      _genre = genre;
      _searching = false;
      _searchController.clear();
    });
    _load();
  }

  void _openFullPlayer() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: P.surface,
      isScrollControlled: true,
      builder: (_) => FullPlayerSheet(controller: _player),
    );
  }

  Widget _buildControls() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _genre == null ? 'Browse' : 'Browse / $_genre',
            style: const TextStyle(
              color: P.text,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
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
          const SizedBox(height: 10),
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
          const SizedBox(height: 12),
          const Text(
            'Genres',
            style: TextStyle(color: P.muted, fontSize: 12),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _genres.length + 1,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final label = index == 0 ? 'All' : _genres[index - 1];
                final selected = index == 0
                    ? _genre == null
                    : _genre == _genres[index - 1];
                return ChoiceChip(
                  label: Text(label),
                  selected: selected,
                  onSelected: (_) =>
                      _selectGenre(index == 0 ? null : _genres[index - 1]),
                  selectedColor: P.primary,
                  backgroundColor: P.surface,
                  labelStyle:
                      TextStyle(color: selected ? P.darkOnAccent : P.text),
                  side: const BorderSide(color: P.border),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildList() {
    if (_loading && _tracks.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: P.primary),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: P.muted, size: 40),
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: P.text),
              ),
              const SizedBox(height: 16),
              OutlinedButton(onPressed: _load, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }
    if (_tracks.isEmpty) {
      return const Center(
        child: Text('No playable tracks found',
            style: TextStyle(color: P.text)),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.only(left: 12, right: 12, bottom: 16),
      itemCount: _tracks.length,
      separatorBuilder: (_, __) => Divider(
        height: 1,
        thickness: 1,
        color: P.border.withValues(alpha: 0.45),
      ),
      itemBuilder: (context, index) => _TrackRow(
        track: _tracks[index],
        rank: index + 1,
        favorite: _favorites.contains(_tracks[index].id),
        controller: _player,
        onFavorite: () => _toggleFavorite(_tracks[index]),
        onPlay: () => _play(_tracks[index]),
        onPlayNext: () => _player.playNext(_tracks[index]),
      ),
    );
  }

  Widget _buildBrowsePane() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildControls(),
          Expanded(child: _buildList()),
        ],
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: P.bg,
      appBar: AppBar(
        backgroundColor: P.surface,
        foregroundColor: P.text,
        leading: IconButton(
          tooltip: 'Back to Chats',
          icon: const Icon(Icons.arrow_back),
          onPressed: _goHome,
        ),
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
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 1100) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _buildBrowsePane()),
                  Container(
                    width: 400,
                    decoration: const BoxDecoration(
                      color: P.surface,
                      border: Border(left: BorderSide(color: P.border)),
                    ),
                    child: NowPlayingPane(controller: _player),
                  ),
                ],
              );
            }
            return Column(
              children: [
                Expanded(child: _buildBrowsePane()),
                MiniPlayer(controller: _player, onExpand: _openFullPlayer),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TrackRow extends StatelessWidget {
  const _TrackRow({
    required this.track,
    required this.rank,
    required this.favorite,
    required this.controller,
    required this.onFavorite,
    required this.onPlay,
    required this.onPlayNext,
  });

  final MusicTrack track;
  final int rank;
  final bool favorite;
  final MusicPlayerController controller;
  final VoidCallback onFavorite;
  final VoidCallback onPlay;
  final VoidCallback onPlayNext;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<MusicTrack?>(
      valueListenable: controller.current,
      builder: (context, current, _) {
        return ValueListenableBuilder<PlayerState>(
          valueListenable: controller.state,
          builder: (context, playback, _) {
            final active = current?.id == track.id;
            final playing = active && playback == PlayerState.playing;
            return ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              leading: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 22,
                    child: Text(
                      '$rank',
                      style: TextStyle(
                        color: active ? P.primary : P.muted,
                        fontSize: 11,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                  ),
                  MusicArtwork(url: track.artworkUrl, size: 46),
                ],
              ),
              title: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active ? P.primary : P.text,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                ),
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
                  if (track.durationSeconds > 0)
                    Text(
                      formatDuration(Duration(seconds: track.durationSeconds)),
                      style: const TextStyle(color: P.muted, fontSize: 11),
                    ),
                  IconButton(
                    tooltip: favorite ? 'Remove favorite' : 'Add favorite',
                    icon: Icon(
                      favorite ? Icons.favorite : Icons.favorite_border,
                      color: favorite ? P.primary : P.muted,
                      size: 20,
                    ),
                    onPressed: onFavorite,
                  ),
                  IconButton(
                    tooltip: playing ? 'Pause' : 'Play',
                    icon: Icon(
                      playing
                          ? Icons.pause_circle_outline
                          : Icons.play_circle_outline,
                      color: P.primary,
                      size: 24,
                    ),
                    onPressed: onPlay,
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_horiz, color: P.muted),
                    onSelected: (value) {
                      if (value == 'next') onPlayNext();
                      if (value == 'open') openOnAudius(context, track);
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(value: 'next', child: Text('Play next')),
                      PopupMenuItem(
                          value: 'open', child: Text('Open on Audius')),
                    ],
                  ),
                ],
              ),
              onTap: onPlay,
            );
          },
        );
      },
    );
  }
}
