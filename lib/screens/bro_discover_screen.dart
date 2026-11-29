import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/discover_video.dart';
import '../services/providers/discover_repository.dart';
import '../services/supabase.dart';
import '../theme/app_colors.dart';

/// Short-form candidate discovery. No media is downloaded, hosted or cached:
/// playback opens YouTube externally so its own controls and branding remain.
class BroDiscoverScreen extends StatefulWidget {
  const BroDiscoverScreen({super.key});

  @override
  State<BroDiscoverScreen> createState() => _BroDiscoverScreenState();
}

class _BroDiscoverScreenState extends State<BroDiscoverScreen> {
  static const _categories = <String>[
    'entertainment',
    'music',
    'news',
    'lifestyle',
    'kenyan',
    'education',
  ];

  final DiscoverRepository _repo = DiscoverRepository();
  final TextEditingController _searchController = TextEditingController();

  List<DiscoverVideo> _videos = <DiscoverVideo>[];
  Set<String> _savedIds = <String>{};
  List<String> _interests = <String>[];
  String? _pageToken;
  String _category = 'entertainment';
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadInterests();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String? get _userId => Supa.currentUser?.id;

  Future<void> _loadInterests() async {
    final userId = _userId;
    if (userId == null) return;
    try {
      final topics = await Supa.getUserInterests(userId);
      if (mounted) setState(() => _interests = topics);
    } catch (_) {
      // Interests are optional; discovery works without them.
    }
  }

  Future<void> _loadSaved() async {
    final userId = _userId;
    if (userId == null) return;
    try {
      final rows = await Supa.getDiscoveredVideos(userId: userId);
      final ids = rows
          .map((row) => row['external_video_id']?.toString())
          .whereType<String>()
          .toSet();
      if (mounted) setState(() => _savedIds = ids);
    } catch (_) {
      // Saved state is best effort and must not block the feed.
    }
  }

  Future<void> _load({bool refresh = false, bool loadMore = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final typed = _searchController.text.trim();
      final page = await _repo.search(
        query: typed.isEmpty ? _category : typed,
        category: typed.isEmpty ? _category : null,
        pageToken: refresh ? null : (loadMore ? _pageToken : null),
      );
      if (!mounted) return;
      setState(() {
        _videos = loadMore ? <DiscoverVideo>[..._videos, ...page.videos] : page.videos;
        _pageToken = page.nextPageToken;
        _loading = false;
      });
      await _loadSaved();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Could not load videos: $e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _toggleSaved(DiscoverVideo video) async {
    final userId = _userId;
    if (userId == null) return;
    final wasSaved = _savedIds.contains(video.videoId);
    setState(() {
      _savedIds = wasSaved
          ? _savedIds.where((id) => id != video.videoId).toSet()
          : <String>{..._savedIds, video.videoId};
    });
    try {
      if (wasSaved) {
        await Supa.removeDiscoveredVideo(
          userId: userId,
          externalVideoId: video.videoId,
        );
      } else {
        await Supa.saveDiscoveredVideo(
          userId: userId,
          provider: video.provider,
          externalVideoId: video.videoId,
          title: video.title,
          creatorName: video.creatorName,
          thumbnailUrl: video.thumbnailUrl,
          canonicalUrl: video.canonicalUrl,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _savedIds = wasSaved
            ? <String>{..._savedIds, video.videoId}
            : _savedIds.where((id) => id != video.videoId).toSet();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update saved videos')),
      );
    }
  }

  Future<void> _toggleInterest(String topic) async {
    final userId = _userId;
    if (userId == null) return;
    final next = _interests.contains(topic)
        ? _interests.where((item) => item != topic).toList()
        : <String>[..._interests, topic];
    setState(() => _interests = next);
    try {
      await Supa.setUserInterests(userId, next);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _interests = next.contains(topic)
            ? next.where((item) => item != topic).toList()
            : <String>[...next, topic];
      });
    }
  }

  Future<void> _openExternal(DiscoverVideo video) async {
    final uri = Uri.tryParse(video.canonicalUrl);
    final opened = uri != null &&
        await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open this video')),
      );
    }
  }

  Widget _buildControls() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _searchController,
            onSubmitted: (_) => _load(refresh: true),
            style: const TextStyle(color: P.text),
            decoration: InputDecoration(
              hintText: 'Search videos',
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
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _categories.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final category = _categories[index];
                return ChoiceChip(
                  label: Text(category),
                  selected: _category == category,
                  onSelected: (_) {
                    setState(() => _category = category);
                    _load(refresh: true);
                  },
                  selectedColor: P.primary,
                  backgroundColor: P.surface,
                  labelStyle: TextStyle(
                    color: _category == category ? P.darkOnAccent : P.text,
                  ),
                  side: const BorderSide(color: P.border),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (final topic in _categories)
                FilterChip(
                  label: Text(topic),
                  selected: _interests.contains(topic),
                  onSelected: (_) => _toggleInterest(topic),
                  selectedColor: P.surfaceHigh,
                  backgroundColor: P.surface,
                  labelStyle: const TextStyle(color: P.text),
                  side: const BorderSide(color: P.border),
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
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
        leading: IconButton(
          tooltip: 'Back to Chats',
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/conversations');
            }
          },
        ),
        title: const Text('Discover'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : () => _load(refresh: true),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 1100
                ? 4
                : constraints.maxWidth >= 700
                    ? 3
                    : constraints.maxWidth >= 500
                        ? 2
                        : 1;
            return CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: _buildControls()),
                if (_loading && _videos.isEmpty)
                  const SliverFillRemaining(
                    child: Center(
                      child: CircularProgressIndicator(color: P.primary),
                    ),
                  )
                else if (_error != null)
                  SliverFillRemaining(
                    child: _ErrorState(
                      message: _error!,
                      onRetry: () => _load(refresh: true),
                    ),
                  )
                else if (_videos.isEmpty)
                  const SliverFillRemaining(child: _EmptyState())
                else
                  SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      childAspectRatio: 0.82,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final video = _videos[index];
                        return _VideoCard(
                          video: video,
                          saved: _savedIds.contains(video.videoId),
                          onOpen: () => _openExternal(video),
                          onSave: () => _toggleSaved(video),
                        );
                      },
                      childCount: _videos.length,
                    ),
                  ),
                if (_pageToken != null && !_loading)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: OutlinedButton.icon(
                        onPressed: () => _load(loadMore: true),
                        icon: const Icon(Icons.expand_more),
                        label: const Text('More'),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _VideoCard extends StatelessWidget {
  const _VideoCard({
    required this.video,
    required this.saved,
    required this.onOpen,
    required this.onSave,
  });

  final DiscoverVideo video;
  final bool saved;
  final VoidCallback onOpen;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: P.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: P.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Container(
                color: P.surfaceLow,
                width: double.infinity,
                child: video.thumbnailUrl == null || video.thumbnailUrl!.isEmpty
                    ? const Icon(Icons.play_circle_outline,
                        color: P.muted, size: 48)
                    : Image.network(
                        video.thumbnailUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const Icon(
                          Icons.broken_image_outlined,
                          color: P.muted,
                          size: 48,
                        ),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: P.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    video.creatorName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: P.muted, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        video.durationSeconds > 0
                            ? '${video.durationSeconds}s'
                            : 'Video',
                        style: const TextStyle(color: P.muted, fontSize: 11),
                      ),
                      IconButton(
                        icon: Icon(
                          saved ? Icons.bookmark : Icons.bookmark_border,
                          color: saved ? P.primary : P.muted,
                          size: 20,
                        ),
                        onPressed: onSave,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: P.muted, size: 40),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: P.text),
            ),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.video_library_outlined, color: P.muted, size: 40),
          SizedBox(height: 12),
          Text(
            'No playable videos found',
            style: TextStyle(color: P.text),
          ),
        ],
      ),
    );
  }
}
