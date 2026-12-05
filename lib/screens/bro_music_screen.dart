import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../models/music_track.dart';
import '../services/music_player_controller.dart';
import '../services/providers/music_repository.dart';
import '../services/supabase.dart';
import '../theme/app_colors.dart';
import '../ui/music_player.dart';
import '../ui/share_track_sheet.dart';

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

enum _MusicSection { explore, favorites, playlists, history }

MusicTrack _trackFromLibraryRow(Map<String, dynamic> row) {
  final nested = row['music_tracks'];
  final data = nested is Map
      ? Map<String, dynamic>.from(nested)
      : <String, dynamic>{};
  // Validate required identifiers so a schema mismatch (e.g. a future
  // migration changing the join shape) fails loudly instead of silently
  // producing an unplayable, empty track.
  final id = data['external_track_id'] ?? row['external_track_id'] ?? '';
  if (id.toString().trim().isEmpty) {
    throw const FormatException(
        'Music library row is missing external_track_id (schema mismatch)');
  }
  return MusicTrack(
    id: id.toString(),
    title: (data['title'] ?? row['title'] ?? 'Unknown title').toString(),
    artistName:
        (data['artist_name'] ?? row['artist_name'] ?? 'Unknown artist').toString(),
    artworkUrl: data['artwork_url'] as String? ?? row['artwork_url'] as String?,
    canonicalUrl: (data['canonical_url'] ?? row['canonical_url'] ?? '').toString(),
    durationSeconds: ((data['duration_seconds'] ?? row['duration_seconds']) as num?)
            ?.toInt() ??
        0,
    provider: (data['provider'] ?? row['provider'] as String?) ?? 'audius',
  );
}

/// Multi-provider catalogue plus local library, with a persistent player that
/// survives navigation.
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
  List<Map<String, dynamic>> _playlists = <Map<String, dynamic>>[];
  Map<String, String> _favoriteRows = <String, String>{};
  bool _searching = false;
  String? _genre;
  MusicProvider _source = MusicProvider.audius;
  _MusicSection _section = _MusicSection.explore;
  bool _loading = false;
  String? _error;
  int _loadGeneration = 0; // Prevents stale responses from overwriting newer requests

  @override
  void initState() {
    super.initState();
    _loadFavorites();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String? get _userId => Supa.currentUser?.id;

  String _trackKey(MusicTrack track) => '${track.provider}:${track.id}';

  static String _sectionLabel(_MusicSection section) => switch (section) {
        _MusicSection.explore => 'Explore',
        _MusicSection.favorites => 'Favorites',
        _MusicSection.playlists => 'Playlists',
        _MusicSection.history => 'History',
      };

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
      final rows = await Supa.getFavoriteTracks(userId: userId);
      final mapped = <String, String>{};
      for (final row in rows) {
        final nested = row['music_tracks'];
        if (nested is! Map) continue;
        final external = nested['external_track_id']?.toString();
        final provider = (nested['provider'] as String?) ?? 'audius';
        final internal = row['track_id']?.toString();
        if (external != null && external.isNotEmpty && internal != null) {
          mapped['$provider:$external'] = internal;
        }
      }
      if (mounted) setState(() => _favoriteRows = mapped);
    } catch (_) {
      // Favorites are optional and must not block the catalogue.
    }
  }

  Future<void> _load() async {
    // Capture the generation at the start of this load
    final myGeneration = ++_loadGeneration;

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      switch (_section) {
        case _MusicSection.explore:
          final query = _searchController.text.trim();
          final page = query.isEmpty
              ? await _repo.trending(genre: _genre, provider: _source)
              : await _repo.search(query: query, provider: _source);
          if (!mounted || myGeneration != _loadGeneration) return;
          setState(() {
            _tracks = page.tracks;
            _loading = false;
          });
          return;
        case _MusicSection.favorites:
          final userId = _userId;
          if (userId == null) throw StateError('Not authenticated');
          final rows = await Supa.getFavoriteTracks(userId: userId);
          final loaded = rows
              .map(_trackFromLibraryRow)
              .where((track) => track.id.isNotEmpty)
              .toList();
          if (!mounted || myGeneration != _loadGeneration) return;
          setState(() {
            _tracks = loaded;
            _loading = false;
          });
          return;
        case _MusicSection.playlists:
          final userId = _userId;
          if (userId == null) throw StateError('Not authenticated');
          final rows = await Supa.getPlaylists(userId: userId);
          if (!mounted || myGeneration != _loadGeneration) return;
          setState(() {
            _playlists = rows;
            _tracks = <MusicTrack>[];
            _loading = false;
          });
          return;
        case _MusicSection.history:
          final userId = _userId;
          if (userId == null) throw StateError('Not authenticated');
          final rows = await Supa.getListeningHistory(userId: userId);
          final seen = <String>{};
          final loaded = rows
              .map(_trackFromLibraryRow)
              .where((track) => track.id.isNotEmpty && seen.add(track.id))
              .toList();
          if (!mounted || myGeneration != _loadGeneration) return;
          setState(() {
            _tracks = loaded;
            _loading = false;
          });
          return;
      }
    } catch (e) {
      if (mounted && myGeneration == _loadGeneration) {
        setState(() {
          _error = 'Could not load music: $e';
          _loading = false;
        });
      }
    }
  }

  void _selectSection(_MusicSection section) {
    setState(() => _section = section);
    _load();
  }

  Future<void> _toggleFavorite(MusicTrack track) async {
    final userId = _userId;
    if (userId == null) return;
    final key = _trackKey(track);
    final wasFavorite = _favoriteRows.containsKey(key);
    final previous = _favoriteRows[key];
    setState(() {
      if (wasFavorite) {
        _favoriteRows.remove(key);
      } else {
        _favoriteRows[key] = 'pending';
      }
    });
    try {
      if (wasFavorite && previous != null) {
        await Supa.removeFavoriteTrack(userId: userId, trackId: previous);
      } else {
        final internal = await Supa.ensureMusicTrack(track);
        await Supa.addFavoriteTrack(
          userId: userId,
          trackId: internal,
        );
        if (mounted) {
          setState(() => _favoriteRows[_trackKey(track)] = internal);
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (wasFavorite && previous != null) {
          _favoriteRows[_trackKey(track)] = previous;
        } else {
          _favoriteRows.remove(_trackKey(track));
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update favorites')),
      );
    }
  }

  Future<void> _play(MusicTrack track) async {
    await _player.play(track, tracks: _tracks);
    unawaited(() async {
      final userId = _userId;
      if (userId == null) return;
      try {
        await Supa.recordMusicPlay(userId: userId, track: track);
      } catch (_) {
        // Playback already started; history must not block listening.
      }
    }());
  }

  Future<void> _playLibraryTrack(MusicTrack stored) async {
    try {
      final fresh = await _repo.track(
        trackId: stored.id,
        provider: MusicProvider.from(stored.provider),
      );
      if (fresh != null && fresh.canStream) {
        await _play(fresh);
        return;
      }
      // Fallback: play stored track directly via proxy if fresh fetch failed
      if (stored.canStream) {
        await _play(stored);
        return;
      }
    } catch (_) {
      // Fall through to the user-facing failure.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not refresh this track')),
      );
    }
  }

  Future<void> _share(MusicTrack track) async {
    final shared = await showShareTrackSheet(context, track);
    if (shared == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Shared to chat')),
      );
    }
  }

  void _selectSource(MusicProvider source) {
    setState(() {
      _source = source;
      _genre = null;
      _searching = false;
      _searchController.clear();
    });
    _load();
  }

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
      builder: (_) => FullPlayerSheet(
        controller: _player,
        onShare: (track) => unawaited(_share(track)),
      ),
    );
  }

  Future<void> _createPlaylist() async {
    final userId = _userId;
    if (userId == null) return;
    final nameController = TextEditingController();
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: P.surface,
        title: const Text(
          'New playlist',
          style: TextStyle(color: P.text),
        ),
        content: TextField(
          controller: nameController,
          autofocus: true,
          style: const TextStyle(color: P.text),
          decoration: const InputDecoration(
            hintText: 'Playlist name',
            hintStyle: TextStyle(color: P.muted),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    final name = nameController.text.trim();
    nameController.dispose();
    if (created != true || name.isEmpty) return;
    try {
      await Supa.savePlaylist(userId: userId, name: name, description: '');
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not create playlist')),
        );
      }
    }
  }

  Future<void> _addToPlaylist(MusicTrack track) async {
    final userId = _userId;
    if (userId == null) return;
    if (_playlists.isEmpty) {
      try {
        final rows = await Supa.getPlaylists(userId: userId);
        if (mounted) setState(() => _playlists = rows);
      } catch (_) {
        // The sheet below will report the empty state.
      }
    }
    if (_playlists.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Create a playlist first')),
        );
      }
      return;
    }
    if (!mounted) return;
    final playlistId = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: P.surface,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(18),
              child: Text(
                'Add to playlist',
                style: TextStyle(color: P.text, fontWeight: FontWeight.w700),
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _playlists.length,
                itemBuilder: (context, index) {
                  final playlist = _playlists[index];
                  return ListTile(
                    title: Text(
                      (playlist['name'] ?? 'Playlist').toString(),
                      style: const TextStyle(color: P.text),
                    ),
                    onTap: () =>
                        Navigator.of(context).pop(playlist['id'] as String),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (playlistId == null) return;
    try {
      final internal = await Supa.ensureMusicTrack(track);
      await Supa.addTrackToPlaylist(
        userId: userId,
        playlistId: playlistId,
        trackId: internal,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Added to playlist')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not add to playlist')),
        );
      }
    }
  }

  void _openPlaylist(Map<String, dynamic> playlist) {
    final id = playlist['id'] as String;
    final name = (playlist['name'] ?? 'Playlist').toString();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: P.surface,
      isScrollControlled: true,
      builder: (_) => _PlaylistSheet(
        playlistId: id,
        name: name,
        controller: _player,
        onPlay: (track) => unawaited(_playLibraryTrack(track)),
      ),
    );
  }

  Widget _sectionControls() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: _MusicSection.values.map((section) {
            final selected = section == _section;
            return ChoiceChip(
              label: Text(_sectionLabel(section)),
              selected: selected,
              onSelected: (_) => _selectSection(section),
              selectedColor: P.primary,
              backgroundColor: P.surface,
              labelStyle:
                  TextStyle(color: selected ? P.darkOnAccent : P.text),
              side: const BorderSide(color: P.border),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Text(
                _section == _MusicSection.explore
                    ? (_genre != null
                        ? 'Browse / $_genre'
                        : 'Explore / ${_source.label}')
                    : _sectionLabel(_section),
                style: const TextStyle(
                  color: P.text,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (_section == _MusicSection.playlists)
              TextButton.icon(
                onPressed: _createPlaylist,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('New'),
              ),
          ],
        ),
      ],
    );
  }

  Widget _exploreControls() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        const Text(
          'Source',
          style: TextStyle(color: P.muted, fontSize: 12),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: MusicProvider.values.map((source) {
            final selected = source == _source;
            return ChoiceChip(
              label: Text(source.label),
              selected: selected,
              onSelected: (_) => _selectSource(source),
              selectedColor: P.primary,
              backgroundColor: P.surface,
              labelStyle:
                  TextStyle(color: selected ? P.darkOnAccent : P.text),
              side: const BorderSide(color: P.border),
            );
          }).toList(),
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
        if (_source.previewOnly)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              '30-second previews from ${_source.label}',
              style: const TextStyle(color: P.muted, fontSize: 12),
            ),
          )
        else ...[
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
      ],
    );
  }

  Widget _buildControls() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionControls(),
          if (_section == _MusicSection.explore) _exploreControls(),
        ],
      ),
    );
  }

  Widget _buildPlaylistList() {
    if (_loading && _playlists.isEmpty) {
      return const Center(child: CircularProgressIndicator(color: P.primary));
    }
    if (_playlists.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  color: P.surfaceHigh,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: P.border),
                ),
                child: const Icon(Icons.queue_music, color: P.muted, size: 48),
              ),
              const SizedBox(height: 16),
              const Text(
                'No playlists yet',
                style: TextStyle(color: P.text, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              const Text(
                'Create your first playlist to save tracks',
                textAlign: TextAlign.center,
                style: TextStyle(color: P.muted, fontSize: 12),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _createPlaylist,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Create Playlist'),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.only(left: 12, right: 12, bottom: 16),
      itemCount: _playlists.length,
      separatorBuilder: (_, __) => Divider(
        height: 1,
        thickness: 1,
        color: P.border.withValues(alpha: 0.45),
      ),
      itemBuilder: (context, index) {
        final playlist = _playlists[index];
        return ListTile(
          leading: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: P.surfaceHigh,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.queue_music, color: P.muted),
          ),
          title: Text(
            (playlist['name'] ?? 'Playlist').toString(),
            style: const TextStyle(color: P.text),
          ),
          subtitle: Text(
            (playlist['description'] ?? '').toString(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: P.muted),
          ),
          trailing: const Icon(Icons.chevron_right, color: P.muted),
          onTap: () => _openPlaylist(playlist),
        );
      },
    );
  }

  Widget _buildList() {
    if (_loading && _tracks.isEmpty && _section != _MusicSection.playlists) {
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
    if (_section == _MusicSection.playlists) return _buildPlaylistList();
    if (_tracks.isEmpty) {
      final isExplore = _section == _MusicSection.explore;
      final icon = switch (_section) {
        _MusicSection.explore => Icons.explore_outlined,
        _MusicSection.favorites => Icons.favorite_border,
        _MusicSection.playlists => Icons.queue_music,
        _MusicSection.history => Icons.history,
      };
      final title = isExplore
          ? 'Nothing to explore yet'
          : 'Nothing in ${_sectionLabel(_section)} yet';
      final subtitle = isExplore
          ? 'Try a different genre, source or search'
          : _section == _MusicSection.favorites
              ? 'Tap the heart on any track to save it here'
              : _section == _MusicSection.history
                  ? 'Tracks you listen to will appear here'
                  : 'Create one to start collecting tracks';
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  color: P.surfaceHigh,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: P.border),
                ),
                child: Icon(icon, color: P.muted, size: 48),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style:
                    const TextStyle(color: P.text, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(color: P.muted, fontSize: 12),
              ),
              if (_error == null && isExplore) ...[
                const SizedBox(height: 16),
                OutlinedButton(onPressed: _load, child: const Text('Refresh')),
              ],
            ],
          ),
        ),
      );
    }
    final fromLibrary = _section != _MusicSection.explore;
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
        favorite: _favoriteRows.containsKey(_trackKey(_tracks[index])),
        controller: _player,
        onFavorite: () => unawaited(_toggleFavorite(_tracks[index])),
        onPlay: () => unawaited(
          fromLibrary ? _playLibraryTrack(_tracks[index]) : _play(_tracks[index]),
        ),
        onPlayNext: () => _player.playNext(_tracks[index]),
        onAddToPlaylist: () => unawaited(_addToPlaylist(_tracks[index])),
        onShare: () => unawaited(_share(_tracks[index])),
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
                    child: NowPlayingPane(
                      controller: _player,
                      onShare: (track) => unawaited(_share(track)),
                    ),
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
    required this.onAddToPlaylist,
    required this.onShare,
  });

  final MusicTrack track;
  final int rank;
  final bool favorite;
  final MusicPlayerController controller;
  final VoidCallback onFavorite;
  final VoidCallback onPlay;
  final VoidCallback onPlayNext;
  final VoidCallback onAddToPlaylist;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<MusicTrack?>(
      valueListenable: controller.current,
      builder: (context, current, _) {
        return ValueListenableBuilder<PlayerState>(
          valueListenable: controller.state,
          builder: (context, playback, _) {
            final active = current?.providerQualifiedId == track.providerQualifiedId;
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
                track.previewOnly
                    ? '${track.artistName} - 30s preview'
                    : track.artistName,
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
                      if (value == 'playlist') onAddToPlaylist();
                      if (value == 'share') onShare();
                      if (value == 'open') openSource(context, track);
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                          value: 'next', child: Text('Play next')),
                      const PopupMenuItem(
                          value: 'playlist', child: Text('Add to playlist')),
                      const PopupMenuItem(
                          value: 'share', child: Text('Send to Chat')),
                      PopupMenuItem(
                        value: 'open',
                        child: Text('Open on ${providerLabel(track.provider)}'),
                      ),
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

class _PlaylistSheet extends StatefulWidget {
  const _PlaylistSheet({
    required this.playlistId,
    required this.name,
    required this.controller,
    required this.onPlay,
  });

  final String playlistId;
  final String name;
  final MusicPlayerController controller;
  final ValueChanged<MusicTrack> onPlay;

  @override
  State<_PlaylistSheet> createState() => _PlaylistSheetState();
}

class _PlaylistSheetState extends State<_PlaylistSheet> {
  List<MusicTrack> _tracks = <MusicTrack>[];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadTracks());
  }

  Future<void> _loadTracks() async {
    final userId = Supa.currentUser?.id;
    if (userId == null) return;
    try {
      final rows = await Supa.getPlaylistTracks(
        userId: userId,
        playlistId: widget.playlistId,
      );
      if (!mounted) return;
      setState(() {
        _tracks = rows
            .map(_trackFromLibraryRow)
            .where((track) => track.id.isNotEmpty)
            .toList();
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Could not load playlist: $e';
        });
      }
    }
  }

  Future<void> _addCurrent() async {
    final track = widget.controller.current.value;
    final userId = Supa.currentUser?.id;
    if (track == null || userId == null) return;
    try {
      final internal = await Supa.ensureMusicTrack(track);
      await Supa.addTrackToPlaylist(
        userId: userId,
        playlistId: widget.playlistId,
        trackId: internal,
      );
      await _loadTracks();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not add track')),
        );
      }
    }
  }

  Future<void> _remove(MusicTrack track) async {
    final userId = Supa.currentUser?.id;
    if (userId == null) return;
    try {
      final internal = await Supa.ensureMusicTrack(track);
      await Supa.removeTrackFromPlaylist(
        userId: userId,
        playlistId: widget.playlistId,
        trackId: internal,
      );
      await _loadTracks();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not remove track')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.name,
                      style: const TextStyle(
                        color: P.text,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => unawaited(_addCurrent()),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Current'),
                  ),
                ],
              ),
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(color: P.primary),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.error_outline, size: 48, color: P.error),
                    const SizedBox(height: 16),
                    const Text(
                      'Failed to load playlist',
                      style: TextStyle(color: P.text, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: const TextStyle(color: P.muted, fontSize: 12),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _loadTracks,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              )
            else if (_tracks.isEmpty)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 120,
                      height: 120,
                      decoration: BoxDecoration(
                        color: P.surfaceHigh,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: P.border),
                      ),
                      child:
                          const Icon(Icons.queue_music, color: P.muted, size: 48),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'No tracks in this playlist',
                      style:
                          TextStyle(color: P.text, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Add the current track or browse to fill it up',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: P.muted, fontSize: 12),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TextButton.icon(
                          onPressed: () => unawaited(_addCurrent()),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Add Current Track'),
                        ),
                      ],
                    ),
                  ],
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  itemCount: _tracks.length,
                  separatorBuilder: (_, __) => Divider(
                    height: 1,
                    color: P.border.withValues(alpha: 0.5),
                  ),
                  itemBuilder: (context, index) {
                    final track = _tracks[index];
                    return ListTile(
                      leading: MusicArtwork(url: track.artworkUrl, size: 42),
                      title: Text(track.title,
                          style: const TextStyle(color: P.text)),
                      subtitle: Text(track.artistName,
                          style: const TextStyle(color: P.muted)),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline,
                            color: P.muted, size: 20),
                        onPressed: () => unawaited(_remove(track)),
                      ),
                      onTap: () {
                        widget.onPlay(track);
                        Navigator.of(context).pop();
                      },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
