import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../models/discover_video.dart';
import '../navigation/app_destinations.dart';
import '../services/providers/discover_feed_controller.dart';
import '../services/providers/discover_repository.dart';
import '../services/supabase.dart';
import '../theme/app_colors.dart' as app_colors;
import '../widgets/responsive_app_shell.dart';

/// Full-bleed short-video discovery feed.
///
/// Videos come from the server-side `youtube-search` function and play through
/// the official YouTube IFrame player; no provider key or media file reaches
/// the client.
class BroDiscoverScreen extends StatefulWidget {
  const BroDiscoverScreen({super.key});

  @override
  State<BroDiscoverScreen> createState() => _BroDiscoverScreenState();
}

class _BroDiscoverScreenState extends State<BroDiscoverScreen>
    with WidgetsBindingObserver {
  final DiscoverFeedController _feed = DiscoverFeedController();
  final PageController _pageController = PageController();
  final Set<String> _savedIds = <String>{};
  final Set<String> _impressions = <String>{};

  YoutubePlayerController? _player;
  String? _playerVideoId;
  int _index = 0;
  bool _muted = true;
  bool _resumeOnForeground = false;

  bool get _isCompact =>
      MediaQuery.sizeOf(context).width < app_colors.adaptiveBreakpoint;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _feed.addListener(_onFeedChanged);
    _loadSavedVideos();
    _feed.load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _feed.removeListener(_onFeedChanged);
    _feed.dispose();
    _pageController.dispose();
    _player?.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final player = _player;
    if (player == null) return;
    if (state == AppLifecycleState.resumed) {
      if (_resumeOnForeground) {
        // Re-apply mute state and re-sync current video before resuming:
        // the feed/page may have advanced (and `loadVideoById` reset YouTube's
        // mute) while the app was backgrounded.
        _syncPlayer();
        if (_muted) {
          player.mute();
        } else {
          player.unMute();
        }
        player.playVideo();
      }
      _resumeOnForeground = false;
    } else {
      _resumeOnForeground = true;
      player.pauseVideo();
    }
  }

  // --- Data ---

  Future<void> _loadSavedVideos() async {
    final user = Supa.currentUser;
    if (user == null) return;
    try {
      final rows = await Supa.getDiscoveredVideos(userId: user.id, limit: 200);
      if (!mounted) return;
      setState(() {
        _savedIds
          ..clear()
          ..addAll(
            rows
                .map((row) => row['external_video_id']?.toString() ?? '')
                .where((id) => id.isNotEmpty),
          );
      });
    } catch (_) {
      // Saved state is cosmetic; the feed still works without it.
    }
  }

  void _onFeedChanged() {
    if (!mounted) return;
    final videos = _feed.videos;
    if (videos.isEmpty) {
      _index = 0;
      _player?.pauseVideo();
    } else if (_index >= videos.length) {
      _index = videos.length - 1;
    }
    _syncPlayer();
    setState(() {});
  }

  /// Keeps a single player controller alive and switches its video as pages
  /// change, instead of building one WebView per page.
  void _syncPlayer() {
    final videos = _feed.videos;
    if (videos.isEmpty) return;
    final index = _index.clamp(0, videos.length - 1);
    final video = videos[index];
    if (_playerVideoId == video.videoId) return;
    _playerVideoId = video.videoId;

    final player = _player;
    if (player == null) {
      _initPlayerWithRetry(video.videoId);
      return;
    }

    player.loadVideoById(videoId: video.videoId, startSeconds: 0);
    if (_muted) {
      player.mute();
    } else {
      player.unMute();
    }
  }

  /// Initializes the YouTube player with exponential backoff retry.
  /// The youtube_player_iframe package can occasionally timeout on first load;
  /// we retry up to 2 times with 2s/5s delays to handle transient network issues.
  Future<void> _initPlayerWithRetry(String videoId) async {
    const maxRetries = 2;
    const delays = <int>[2000, 5000]; // milliseconds
    for (int attempt = 0; attempt <= maxRetries; attempt++) {
      try {
        _player = YoutubePlayerController.fromVideoId(
          videoId: videoId,
          autoPlay: true,
          params: YoutubePlayerParams(
            mute: _muted,
            showControls: true,
            showFullscreenButton: true,
            playsInline: true,
            strictRelatedVideos: true,
            privacyEnhancedMode: true,
          ),
        );
        return; // Success
      } catch (e) {
        if (attempt == maxRetries) {
          debugPrint('YouTube player init failed after $maxRetries retries: $e');
          await Sentry.captureException(e);
          // Don't rethrow — the UI will show a blank player and the user can retry.
          return;
        }
        debugPrint('YouTube player init attempt ${attempt + 1} failed: $e, retrying...');
        await Future.delayed(Duration(milliseconds: delays[attempt]));
      }
    }
  }

  void _selectTopic(String topic) {
    if (topic == _feed.topic) return;
    _impressions.clear();
    _player?.pauseVideo();
    if (_pageController.hasClients) _pageController.jumpToPage(0);
    setState(() => _index = 0);
    _playerVideoId = null;
    _feed.load(topic: topic);
  }

  void _retry() => _feed.load();

  void _onPageChanged(int index) {
    final videos = _feed.videos;
    if (index < 0 || index >= videos.length) return;
    setState(() => _index = index);
    _syncPlayer();
    _recordImpression(videos[index]);
    if (index >= videos.length - 3) _feed.loadMore();
  }

  // --- Actions ---

  void _toggleMute() {
    setState(() => _muted = !_muted);
    final player = _player;
    if (player == null) return;
    if (_muted) {
      player.mute();
    } else {
      player.unMute();
    }
  }

  Future<void> _toggleSave(DiscoverVideo video) async {
    final user = Supa.currentUser;
    if (user == null) {
      _toast('Sign in to save videos');
      return;
    }
    final wasSaved = _savedIds.contains(video.videoId);
    setState(() {
      if (wasSaved) {
        _savedIds.remove(video.videoId);
      } else {
        _savedIds.add(video.videoId);
      }
    });

    try {
      if (wasSaved) {
        await Supa.removeDiscoveredVideo(
          userId: user.id,
          externalVideoId: video.videoId,
        );
      } else {
        await Supa.saveDiscoveredVideo(
          userId: user.id,
          provider: video.provider,
          externalVideoId: video.videoId,
          title: video.title,
          creatorName: video.creatorName,
          thumbnailUrl: video.thumbnailUrl ?? '',
          canonicalUrl: video.canonicalUrl,
        );
        await Supa.recordDiscoverEvent(
          userId: user.id,
          provider: video.provider,
          externalContentId: video.videoId,
          eventType: 'save',
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (wasSaved) {
          _savedIds.add(video.videoId);
        } else {
          _savedIds.remove(video.videoId);
        }
      });
      _toast('Could not update saved videos');
    }
  }

  Future<void> _copyLink(DiscoverVideo video) async {
    await Clipboard.setData(ClipboardData(text: video.canonicalUrl));
    _toast('Link copied');
  }

  Future<void> _hideVideo(DiscoverVideo video) async {
    _feed.hide(video);
    if (_pageController.hasClients) _pageController.jumpToPage(0);
    if (mounted) setState(() => _index = 0);
    if (_feed.videos.isEmpty && _feed.hasMore) _feed.loadMore();

    final user = Supa.currentUser;
    if (user == null) return;
    try {
      await Supa.recordDiscoverEvent(
        userId: user.id,
        provider: video.provider,
        externalContentId: video.videoId,
        eventType: 'not_interested',
      );
    } catch (_) {
      // Best-effort signal.
    }
  }

  Future<void> _recordImpression(DiscoverVideo video) async {
    if (!_impressions.add(video.videoId)) return;
    final user = Supa.currentUser;
    if (user == null) return;
    try {
      // Use the dedicated impression method which adds server-side
      // deduplication (1-hour window per user/content) via DB trigger.
      await Supa.recordDiscoverImpression(
        userId: user.id,
        provider: video.provider,
        externalContentId: video.videoId,
      );
    } catch (_) {
      // Best-effort signal. Server-side trigger also dedupes.
    }
  }

  Future<void> _openSearch() async {
    _player?.pauseVideo();
    final result = await showModalBottomSheet<DiscoverVideo>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) =>
          _DiscoverSearchSheet(repository: DiscoverRepository()),
    );
    if (result == null || !mounted) {
      _player?.playVideo();
      return;
    }
    _feed.open(result);
    if (_pageController.hasClients) _pageController.jumpToPage(0);
    setState(() => _index = 0);
    _playerVideoId = null;
    _syncPlayer();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // --- UI ---

  @override
  Widget build(BuildContext context) {
    final videos = _feed.videos;
    return ResponsiveAppShell(
      title: 'Discover',
      subtitle: _isCompact ? null : 'Short videos picked for you',
      navIndex: AppNav.discover,
      backgroundColor: Colors.black,
      actions: [
        IconButton(
          tooltip: 'Search videos',
          icon: const Icon(Icons.search_rounded),
          onPressed: _openSearch,
        ),
        IconButton(
          tooltip: _muted ? 'Unmute' : 'Mute',
          icon: Icon(
            _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
          ),
          onPressed: _toggleMute,
        ),
        const SizedBox(width: 4),
      ],
      body: Stack(
        children: [
          Positioned.fill(
            child: videos.isEmpty
                ? _buildEmptyState()
                : PageView.builder(
                    controller: _pageController,
                    scrollDirection: Axis.vertical,
                    itemCount: videos.length,
                    onPageChanged: _onPageChanged,
                    itemBuilder: (context, index) => _buildPage(
                      videos[index],
                      active: index == _index,
                    ),
                  ),
          ),
          if (videos.isNotEmpty)
            Positioned(top: 0, left: 0, right: 0, child: _buildTopicBar()),
          if (_feed.isLoadingMore)
            const Positioned(
              bottom: 10,
              left: 0,
              right: 0,
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    if (_feed.isLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(strokeWidth: 2),
            SizedBox(height: 16),
            Text(
              'Finding videos for you',
              style: TextStyle(color: Colors.white70, fontSize: 14),
            ),
          ],
        ),
      );
    }

    final hasError = _feed.error != null;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              hasError ? Icons.wifi_off_rounded : Icons.video_library_outlined,
              color: Colors.white54,
              size: 44,
            ),
            const SizedBox(height: 14),
            Text(
              hasError ? _feed.error! : 'Nothing to watch yet',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Try another topic, or search for something specific.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 13),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: hasError
                  ? _retry
                  : () => _selectTopic(DiscoverFeedController.topics.first),
              child: Text(hasError ? 'Retry' : 'Browse music'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopicBar() {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            itemCount: DiscoverFeedController.topics.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final topic = DiscoverFeedController.topics[index];
              final selected = topic == _feed.topic;
              return GestureDetector(
                onTap: () => _selectTopic(topic),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? app_colors.P.primary
                        : Colors.black.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: selected
                          ? app_colors.P.primary
                          : Colors.white.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    DiscoverFeedController.labelFor(topic),
                    style: TextStyle(
                      color:
                          selected ? app_colors.P.darkOnAccent : Colors.white,
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildPage(DiscoverVideo video, {required bool active}) {
    final saved = _savedIds.contains(video.videoId);
    return Stack(
      fit: StackFit.expand,
      children: [
        _buildBackdrop(video),
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xB3000000),
                  Color(0x33000000),
                  Colors.transparent,
                  Colors.transparent,
                  Color(0xE6000000),
                ],
                stops: [0, 0.22, 0.4, 0.62, 1],
              ),
            ),
          ),
        ),
        if (active && _player != null)
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: YoutubePlayer(
                      key: ValueKey(video.videoId),
                      controller: _player!,
                      autoFullScreen: false,
                      enableFullScreenOnVerticalDrag: false,
                    ),
                  ),
                ),
              ),
            ),
          ),
        Positioned(
          left: 16,
          right: 86,
          bottom: 22,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: app_colors.P.primary,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      _initial(video.creatorName),
                      style: const TextStyle(
                        color: app_colors.P.darkOnAccent,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      video.creatorName.isEmpty ? 'YouTube' : video.creatorName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                video.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  height: 1.28,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(
                    Icons.remove_red_eye_outlined,
                    color: Colors.white60,
                    size: 14,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${_compactCount(video.viewCount)} views',
                    style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Icon(
                    Icons.favorite_border_rounded,
                    color: Colors.white60,
                    size: 14,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _compactCount(video.likeCount),
                    style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.18),
                  ),
                ),
                child: Text(
                  '#${_feed.topic}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        Positioned(
          right: 10,
          bottom: 120,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _RailButton(
                icon: saved
                    ? Icons.bookmark_rounded
                    : Icons.bookmark_border_rounded,
                label: saved ? 'Saved' : 'Save',
                active: saved,
                onTap: () => _toggleSave(video),
              ),
              const SizedBox(height: 16),
              _RailButton(
                icon: Icons.link_rounded,
                label: 'Copy',
                onTap: () => _copyLink(video),
              ),
              const SizedBox(height: 16),
              _RailButton(
                icon: Icons.visibility_off_outlined,
                label: 'Hide',
                onTap: () => _hideVideo(video),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBackdrop(DiscoverVideo video) {
    final thumbnail = video.thumbnailUrl;
    if (thumbnail == null || thumbnail.isEmpty) {
      return const ColoredBox(color: Colors.black);
    }
    return Image.network(
      thumbnail,
      fit: BoxFit.cover,
      color: Colors.black.withValues(alpha: 0.35),
      colorBlendMode: BlendMode.darken,
      errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black),
    );
  }
}

/// Instagram-style round action on the right edge of a page.
class _RailButton extends StatelessWidget {
  const _RailButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: Colors.black.withValues(alpha: 0.45),
            shape: const CircleBorder(
              side: BorderSide(color: Colors.white24, width: 1),
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(11),
                child: Icon(
                  icon,
                  size: 23,
                  color: active ? app_colors.P.primary : Colors.white,
                ),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Debounced search over the same repository, shown as a bottom sheet.
class _DiscoverSearchSheet extends StatefulWidget {
  const _DiscoverSearchSheet({required this.repository});

  final DiscoverRepository repository;

  @override
  State<_DiscoverSearchSheet> createState() => _DiscoverSearchSheetState();
}

class _DiscoverSearchSheetState extends State<_DiscoverSearchSheet> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;
  List<DiscoverVideo> _results = const [];
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();
    if (query.isEmpty) {
      setState(() {
        _results = const [];
        _error = null;
        _loading = false;
      });
      return;
    }
    _debounce = Timer(
      const Duration(milliseconds: 450),
      () => _search(query),
    );
  }

  Future<void> _search(String query) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.repository.search(
        query: query,
        maxResults: 12,
      );
      if (!mounted) return;
      setState(() {
        _results = page.videos;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Search failed';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: FractionallySizedBox(
        heightFactor: 0.86,
        child: Material(
          color: app_colors.P.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                Container(
                  width: 42,
                  height: 4,
                  margin: const EdgeInsets.only(top: 10, bottom: 12),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    controller: _controller,
                    autofocus: true,
                    onChanged: _onChanged,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (value) {
                      _debounce?.cancel();
                      if (value.trim().isNotEmpty) _search(value.trim());
                    },
                    style: const TextStyle(color: Colors.white, fontSize: 15),
                    decoration: InputDecoration(
                      hintText: 'Search videos, creators, topics',
                      hintStyle: const TextStyle(color: Colors.white38),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        color: Colors.white54,
                      ),
                      filled: true,
                      fillColor: app_colors.P.surfaceHigh,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(26),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(child: _buildResults()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResults() {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Text(
          _error!,
          style: const TextStyle(color: app_colors.P.muted, fontSize: 14),
        ),
      );
    }
    if (_results.isEmpty) {
      return const Center(
        child: Text(
          'Search for a topic to start watching',
          style: TextStyle(color: app_colors.P.muted, fontSize: 13),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      itemCount: _results.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final video = _results[index];
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => Navigator.of(context).pop(video),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 104,
                  height: 58,
                  child: video.thumbnailUrl == null
                      ? const ColoredBox(color: app_colors.P.surfaceHigh)
                      : Image.network(
                          video.thumbnailUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              const ColoredBox(color: app_colors.P.surfaceHigh),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      video.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      video.creatorName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: app_colors.P.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

String _initial(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return '?';
  return trimmed[0].toUpperCase();
}

String _compactCount(int value) {
  if (value >= 1000000000) {
    final billions = value / 1000000000;
    // Round-half-up to 1 decimal for values < 10B, otherwise integer
    final rounded =
        billions < 10 ? (billions * 10).round() / 10.0 : billions.round();
    return '${rounded.toStringAsFixed(billions < 10 ? 1 : 0)}B';
  }
  if (value >= 1000000) {
    final millions = value / 1000000;
    // Round-half-up to 1 decimal for values < 10M, otherwise integer
    // (e.g. 1,050,000 -> "1.1M", 10,500,000 -> "11M")
    final rounded =
        millions < 10 ? (millions * 10).round() / 10.0 : millions.round();
    return '${rounded.toStringAsFixed(millions < 10 ? 1 : 0)}M';
  }
  if (value >= 1000) {
    final thousands = value / 1000;
    // Round-half-up to 1 decimal for values < 10K, otherwise integer
    // (e.g. 1,050 -> "1.1K", 10,500 -> "11K")
    final rounded =
        thousands < 10 ? (thousands * 10).round() / 10.0 : thousands.round();
    return '${rounded.toStringAsFixed(thousands < 10 ? 1 : 0)}K';
  }
  return '$value';
}
