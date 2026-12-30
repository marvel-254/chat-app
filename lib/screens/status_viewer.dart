import 'dart:async';

import 'package:flutter/material.dart';
import '../theme/app_colors.dart' as app_colors;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:video_player/video_player.dart';
import 'package:audioplayers/audioplayers.dart';

import '../models/profile.dart';
import '../services/private_media_cache.dart';
import '../services/status_feed.dart';
import '../services/status_media_meta.dart';
import '../services/supabase.dart';
import '../services/status_reactions.dart';
import '../ui/errors.dart';
import '../ui/states.dart';
import '../ui/motion.dart';
import '../widgets/cached_image.dart';
import '../widgets/hold_to_delete_button.dart';
import 'chat/widgets/avatar.dart';

const _statusViewDuration = Duration(minutes: 2, seconds: 30);
const _reactionEmojis = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

class StatusViewerScreen extends StatefulWidget {
  const StatusViewerScreen({
    super.key,
    required this.userId,
    this.peerUserIds = const [],
    this.loadStatuses = Supa.fetchStatusesOnce,
    this.recordView = Supa.recordStatusView,
    this.currentUserId = _currentUserId,
    this.statusMediaUrl = Supa.statusMediaUrl,
  });

  final String userId;
  final List<String> peerUserIds;
  final Future<List<StatusPost>> Function() loadStatuses;
  final Future<void> Function(String statusId) recordView;
  final String? Function() currentUserId;
  final Future<String?> Function(String? mediaPath) statusMediaUrl;

  static String? _currentUserId() {
    try {
      return Supa.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  @override
  State<StatusViewerScreen> createState() => _StatusViewerScreenState();
}

class _StatusViewerScreenState extends State<StatusViewerScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress;
  List<StatusPost> _posts = [];
  int _index = 0;
  bool _loading = true;
  String? _error;
  bool _paused = false;
  bool _autoAdvanceEnabled = true;
  final FocusNode _keyFocus = FocusNode(debugLabel: 'status-viewer');
  Map<String, List<StatusReaction>> _reactions = {};
  String? _myReaction;
  bool _showReactions = false;
  bool _instantStoryTransition = false;
  OverlayEntry? _reactionOverlay;

  StatusPost? get _current =>
      _posts.isEmpty ? null : _posts[_index.clamp(0, _posts.length - 1)];

  bool get _isMine => widget.userId == widget.currentUserId();

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(
      vsync: this,
      duration: _statusViewDuration,
      animationBehavior: AnimationBehavior.preserve,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) _next();
      });
    _load();
    _loadReactions();
  }

  Future<void> _load() async {
    try {
      final posts = await widget.loadStatuses().timeout(
            const Duration(seconds: 10),
          );
      final mine = posts.where((p) => p.userId == widget.userId).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      if (!mounted) return;
      setState(() {
        _posts = mine;
        _loading = false;
        _error = mine.isEmpty ? 'This status expired.' : null;
      });
      if (mine.isNotEmpty) {
        _startAutoAdvance();
        unawaited(widget.recordView(mine.first.id));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            friendlyErrorMessage(e, fallback: "We couldn't open that status.");
      });
    }
  }

  void _startAutoAdvance() {
    final reduceMotion = reduceMotionOf(context);
    _autoAdvanceEnabled = !reduceMotion;
    if (_autoAdvanceEnabled && !_paused) {
      _progress.forward(from: 0);
    }
  }

  Future<void> _loadReactions() async {
    if (_current == null) return;
    try {
      final reactions =
          await StatusReactionsService.getReactionsGrouped(_current!.id);
      final myReaction =
          await StatusReactionsService.getMyReaction(_current!.id);
      if (!mounted) return;
      setState(() {
        _reactions = reactions;
        _myReaction = myReaction;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _keyFocus.dispose();
    _progress.dispose();
    _reactionOverlay?.remove();
    super.dispose();
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      _previous();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _next();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space) {
      if (_paused) {
        _resume();
      } else {
        _pause();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && mounted && context.canPop()) {
      _dismissReactions();
      if (_reactionOverlay != null) {
        return KeyEventResult.handled;
      }
      context.pop();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyR && _showReactions == false) {
      _toggleReactions();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete && _isMine) {
      unawaited(_delete());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  bool _usesContinuousMedia(StatusPost? post) =>
      post?.mediaType == 'audio' || post?.mediaType == 'video';

  void _showPostAt(int index) {
    final previous = _current;
    final next = _posts[index];
    setState(() {
      _instantStoryTransition =
          _usesContinuousMedia(previous) || _usesContinuousMedia(next);
      _index = index;
    });
    if (_autoAdvanceEnabled && !_paused) {
      _progress.forward(from: 0);
    } else {
      _progress.stop();
      _progress.value = 0;
    }
    unawaited(widget.recordView(next.id));
    _loadReactions();
  }

  void _next() {
    if (_index + 1 < _posts.length) {
      _showPostAt(_index + 1);
      return;
    }
    final pos = widget.peerUserIds.indexOf(widget.userId);
    if (pos >= 0 && pos + 1 < widget.peerUserIds.length) {
      context.pushReplacement('/status/view/${widget.peerUserIds[pos + 1]}',
          extra: widget.peerUserIds);
      return;
    }
    if (mounted && context.canPop()) context.pop();
  }

  void _previous() {
    if (_index > 0) {
      _showPostAt(_index - 1);
      return;
    }
    final pos = widget.peerUserIds.indexOf(widget.userId);
    if (pos > 0) {
      context.pushReplacement('/status/view/${widget.peerUserIds[pos - 1]}',
          extra: widget.peerUserIds);
      return;
    }
    if (mounted && context.canPop()) context.pop();
  }

  void _pause() {
    setState(() {
      _paused = true;
    });
    _progress.stop();
  }

  void _resume() {
    if (!_paused) return;
    setState(() {
      _paused = false;
    });
    if (_autoAdvanceEnabled) {
      _progress.forward();
    }
  }

  void _togglePauseResume() {
    if (_paused) {
      _resume();
    } else {
      _pause();
    }
  }

  void _toggleReactions() {
    if (_showReactions) {
      _dismissReactions();
    } else {
      _showReactionPicker();
    }
  }

  void _showReactionPicker() {
    final post = _current;
    if (post == null) return;

    final overlay = Overlay.of(context);
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null) return;

    _reactionOverlay = OverlayEntry(
      builder: (ctx) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: _dismissReactions,
              behavior: HitTestBehavior.opaque,
              child: Container(color: Colors.transparent),
            ),
          ),
          Positioned(
            bottom: 100,
            left: 16,
            right: 16,
            child: Material(
              color: Colors.transparent,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .surface
                      .withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: Colors.white24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.3),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final emoji in _reactionEmojis) ...[
                      const SizedBox(width: 4),
                      _ReactionButton(
                        emoji: emoji,
                        isSelected: _myReaction == emoji,
                        count: _reactions[emoji]?.length ?? 0,
                        onTap: () => _sendReaction(emoji),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );

    overlay.insert(_reactionOverlay!);
    setState(() => _showReactions = true);
  }

  void _dismissReactions() {
    _reactionOverlay?.remove();
    _reactionOverlay = null;
    setState(() => _showReactions = false);
  }

  Future<void> _sendReaction(String emoji) async {
    final post = _current;
    if (post == null) return;

    try {
      if (_myReaction == emoji) {
        await StatusReactionsService.removeReaction(post.id);
        setState(() => _myReaction = null);
      } else {
        await StatusReactionsService.upsertReaction(
            statusId: post.id, emoji: emoji);
        setState(() => _myReaction = emoji);
      }
      _loadReactions();
      _dismissReactions();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't send reaction")),
        );
      }
    }
  }

  Future<void> _delete() async {
    final post = _current;
    if (post == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this status?'),
        content: const Text("It'll disappear for everyone right away."),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep')),
          HoldToDeleteButton(
              label: 'Delete',
              semanticsLabel: 'Hold to delete status',
              onConfirm: () => Navigator.pop(ctx, true)),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Supa.deleteStatus(post.id);
      if (!mounted) return;
      context.go('/status');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              friendlyErrorMessage(e, fallback: "We couldn't delete that."))));
    }
  }

  Future<void> _reply() async {
    try {
      final conv = await Supa.getOrCreateDM(widget.userId);
      if (mounted) context.go('/chat/${conv.id}');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(friendlyErrorMessage(e,
              fallback: "We couldn't open that chat."))));
    }
  }

  Future<void> _openInsights() async {
    if (!_isMine || _current == null) return;
    context.push('/status/insights/${_current!.id}');
  }

  @override
  Widget build(BuildContext context) {
    final post = _current;
    final reduceMotion = reduceMotionOf(context);

    return Focus(
      autofocus: true,
      focusNode: _keyFocus,
      onKeyEvent: _onKeyEvent,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: Theme.of(context).colorScheme.surface,
          body: _loading
              ? const AppLoader()
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(_error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                                fontSize: 16)),
                      ),
                    )
                  : GestureDetector(
                      onLongPressStart: (_) => _pause(),
                      onLongPressEnd: (_) => _resume(),
                      onVerticalDragEnd: (d) {
                        if (d.primaryVelocity != null &&
                            d.primaryVelocity! > 280) {
                          if (context.canPop()) context.pop();
                        }
                      },
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // Navigation sits below media controls. Ordinary
                          // images do not consume taps, while Retry/replay
                          // buttons remain reachable above this layer.
                          Row(
                            children: [
                              Expanded(
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: Semantics(
                                    label: 'Previous status',
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: _previous,
                                      child: const SizedBox.expand(),
                                    ),
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 2,
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: Semantics(
                                    label: 'Next status',
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: _next,
                                      child: const SizedBox.expand(),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          AnimatedSwitcher(
                            duration: reduceMotion || _instantStoryTransition
                                ? Duration.zero
                                : const Duration(milliseconds: 220),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                              opacity: animation,
                              child: child,
                            ),
                            child: _Backdrop(
                              key: ValueKey(post!.id),
                              post: post,
                              statusMediaUrl: widget.statusMediaUrl,
                              imageDescription: post.imageDescription,
                              cacheAccountId: widget.currentUserId(),
                            ),
                          ),
                          SafeArea(
                            child: Column(
                              children: [
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(8, 8, 8, 0),
                                  child: Row(
                                    children: [
                                      for (var i = 0;
                                          i < _posts.length;
                                          i++) ...[
                                        if (i > 0) const SizedBox(width: 4),
                                        Expanded(
                                          child: AnimatedBuilder(
                                            animation: _progress,
                                            builder: (_, __) {
                                              final value = i < _index
                                                  ? 1.0
                                                  : i == _index
                                                      ? _progress.value
                                                      : 0.0;
                                              return Semantics(
                                                label:
                                                    'Status ${i + 1} of ${_posts.length}, ${i < _index ? 'viewed' : i == _index ? 'viewing' : 'upcoming'}',
                                                child: ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(99),
                                                  child:
                                                      LinearProgressIndicator(
                                                    value: value,
                                                    minHeight: 3,
                                                    backgroundColor:
                                                        Colors.white24,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                ListTile(
                                  leading: Avatar(
                                    name: post.userInitial,
                                    url: post.userAvatarUrl,
                                    digitalConfig: post.userAvatarConfig,
                                    size: 40,
                                  ),
                                  title: Text(post.userLabel,
                                      style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurface,
                                          fontWeight: FontWeight.w700)),
                                  subtitle: Text(
                                    '${statusTimeAgo(post.createdAt, DateTime.now())} · ${statusTimeLeft(post.expiresAt, DateTime.now())}',
                                    style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                        fontSize: 12),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (_isMine) ...[
                                        IconButton(
                                          tooltip: 'Delete',
                                          onPressed: _delete,
                                          icon: const Icon(Icons.delete_outline,
                                              color: Colors.white),
                                        ),
                                        IconButton(
                                          tooltip: 'View insights',
                                          onPressed: _openInsights,
                                          icon: const Icon(
                                              Icons.analytics_outlined,
                                              color: Colors.white),
                                        ),
                                      ],
                                      IconButton(
                                        tooltip: _paused
                                            ? 'Resume auto-advance'
                                            : 'Pause auto-advance',
                                        onPressed: _togglePauseResume,
                                        icon: Icon(
                                          _paused
                                              ? Icons.play_arrow
                                              : Icons.pause,
                                          color: Colors.white,
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Close',
                                        onPressed: () => context.pop(),
                                        icon: const Icon(Icons.close,
                                            color: Colors.white),
                                      ),
                                    ],
                                  ),
                                ),
                                const Spacer(),
                                if (!_isMine)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        16, 0, 16, 20),
                                    child: Column(
                                      children: [
                                        FilledButton.tonalIcon(
                                          onPressed: _reply,
                                          icon: const Icon(Icons.reply),
                                          label: const Text('Reply in chat'),
                                          style: FilledButton.styleFrom(
                                            backgroundColor: Colors.white
                                                .withValues(alpha: 0.12),
                                            foregroundColor: Theme.of(context)
                                                .colorScheme
                                                .onSurface,
                                            minimumSize:
                                                const Size.fromHeight(48),
                                          ),
                                        ),
                                        if (reduceMotion ||
                                            !_autoAdvanceEnabled)
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(top: 8),
                                            child: Text(
                                              'Auto-advance disabled (reduced motion)',
                                              style: TextStyle(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                                fontSize: 11,
                                              ),
                                            ),
                                          ),
                                        const SizedBox(height: 8),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            IconButton.filledTonal(
                                              tooltip: 'Add reaction (R)',
                                              onPressed: _toggleReactions,
                                              icon: const Icon(
                                                  Icons.add_reaction_outlined),
                                              style: IconButton.styleFrom(
                                                backgroundColor: Colors.white
                                                    .withValues(alpha: 0.12),
                                                foregroundColor:
                                                    Theme.of(context)
                                                        .colorScheme
                                                        .onSurface,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            if (_reactions.isNotEmpty)
                                              _ReactionSummary(
                                                reactions: _reactions,
                                                myReaction: _myReaction,
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
        ),
      ),
    );
  }
}

class _ReactionButton extends StatelessWidget {
  const _ReactionButton({
    required this.emoji,
    required this.isSelected,
    required this.count,
    required this.onTap,
  });

  final String emoji;
  final bool isSelected;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'React with $emoji${count > 0 ? ', $count reactions' : ''}',
      button: true,
      selected: isSelected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? Colors.white.withValues(alpha: 0.3)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            border:
                isSelected ? Border.all(color: Colors.white, width: 2) : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(emoji, style: const TextStyle(fontSize: 18)),
              if (count > 0) ...[
                const SizedBox(width: 4),
                Text('$count',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    )),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ReactionSummary extends StatelessWidget {
  const _ReactionSummary({
    required this.reactions,
    required this.myReaction,
  });

  final Map<String, List<StatusReaction>> reactions;
  final String? myReaction;

  @override
  Widget build(BuildContext context) {
    final total = reactions.values.fold(0, (sum, list) => sum + list.length);
    return Semantics(
      label: '$total reactions',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in reactions.entries.take(3)) ...[
              Text(entry.key, style: const TextStyle(fontSize: 14)),
              const SizedBox(width: 2),
              Text(
                '${entry.value.length}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 6),
            ],
            if (reactions.length > 3)
              Text(
                '+${reactions.length - 3} more',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
          ],
        ),
      ),
    );
  }
}

class _Backdrop extends StatefulWidget {
  const _Backdrop({
    super.key,
    required this.post,
    required this.statusMediaUrl,
    this.imageDescription,
    this.cacheAccountId,
  });
  final StatusPost post;
  final Future<String?> Function(String? mediaPath) statusMediaUrl;
  final String? imageDescription;
  final String? cacheAccountId;

  @override
  State<_Backdrop> createState() => _BackdropState();
}

class _BackdropState extends State<_Backdrop> {
  String? _mediaUrl;
  String? _mediaError;
  bool _resolving = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_resolve());
  }

  @override
  void didUpdateWidget(covariant _Backdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post.id != widget.post.id ||
        oldWidget.post.mediaPath != widget.post.mediaPath ||
        oldWidget.cacheAccountId != widget.cacheAccountId) {
      _mediaUrl = null;
      _mediaError = null;
      unawaited(_resolve());
    }
  }

  Future<void> _resolve() async {
    final generation = ++_generation;
    final path = widget.post.mediaPath;
    if (!mounted) return;
    if (path == null || path.trim().isEmpty) {
      setState(() {
        _mediaUrl = null;
        _mediaError = null;
        _resolving = false;
      });
      return;
    }
    setState(() {
      _mediaUrl = null;
      _resolving = true;
      _mediaError = null;
    });
    try {
      final url = await widget.statusMediaUrl(path);
      if (!mounted || generation != _generation) return;
      if (url == null || url.isEmpty) {
        throw StateError('No media URL');
      }
      setState(() {
        _mediaUrl = url;
        _resolving = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _mediaUrl = null;
        _mediaError = 'This media could not be loaded.';
        _resolving = false;
      });
    }
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final colors = app_colors.StatusPalette.backdrops[
        post.userId.hashCode.abs() % app_colors.StatusPalette.backdrops.length];
    final media = _mediaUrl;
    final hasImageDesc = widget.imageDescription != null &&
        widget.imageDescription!.trim().isNotEmpty;

    return Semantics(
      label: hasImageDesc
          ? 'Status image. ${widget.imageDescription}'
          : post.hasText
              ? 'Status text: ${post.content}'
              : 'Status with mood ${post.mood ?? 'none'}',
      image: hasImageDesc,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _buildMedia(post, media, colors),
          IgnorePointer(
            child: Container(color: Colors.black.withValues(alpha: 0.22)),
          ),
          if (post.mood != null)
            Positioned(
              top: 120,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Semantics(
                  label: 'Mood: ${post.mood}',
                  child: Text(post.mood!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 64)),
                ),
              ),
            ),
          if (post.hasText)
            Center(
              child: IgnorePointer(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Text(
                    post.content!.trim(),
                    textAlign: post.textAlign == 'left'
                        ? TextAlign.left
                        : post.textAlign == 'right'
                            ? TextAlign.right
                            : TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                      shadows: [
                        Shadow(color: Colors.black54, blurRadius: 12)
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMedia(StatusPost post, String? media, List<Color> colors) {
    final type = statusMediaKind(post.mediaType);
    if (media == null) {
      if (_resolving) return _wash(post, colors);
      final mediaError = _mediaError;
      if (mediaError != null) {
        return _MediaUnavailable(message: mediaError, onRetry: _resolve);
      }
      return _wash(post, colors);
    }
    final resolvedMedia = media;
    switch (type) {
      case 'video':
        return _VideoPlayerWidget(
          url: resolvedMedia,
          fallback: _wash(post, colors),
        );
      case 'audio':
        return _AudioPlayerWidget(
          url: resolvedMedia,
          fallback: _wash(post, colors),
        );
      default:
        // Apply the persisted framing so the viewer matches the composer
        // preview (#243). Defaults (scale 1.0, centered) reproduce the old
        // full-bleed cover look for legacy rows. The image fills the screen
        // (cover) and is zoomed/panned by the framing transform.
        final scale = (post.mediaScale <= 0) ? 1.0 : post.mediaScale;
        final offsetX = post.mediaOffsetX.clamp(-1.0, 1.0);
        final offsetY = post.mediaOffsetY.clamp(-1.0, 1.0);
        return LayoutBuilder(
          builder: (context, constraints) {
            return Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  child: Transform.scale(
                    scale: scale,
                    alignment: Alignment.center,
                    child: Align(
                      alignment: Alignment(offsetX, offsetY),
                      child: SizedBox(
                        width: constraints.maxWidth,
                        height: constraints.maxHeight,
                        child: CachedImage(
                          key: ValueKey('status-image-${post.id}-$_generation'),
                          url: resolvedMedia,
                          fit: BoxFit.cover,
                          cacheKey: privateMediaCacheKey(
                            accountId: widget.cacheAccountId,
                            bucket: 'status-media',
                            objectPath: post.mediaPath ?? '',
                            variant: 'full',
                          ),
                          placeholder: IgnorePointer(
                            child: ColoredBox(
                              color: Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest
                                  .withValues(alpha: 0.5),
                            ),
                          ),
                          errorWidget: _MediaUnavailable(
                            message: 'This image could not be loaded.',
                            onRetry: _resolve,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
    }
  }

  Widget _wash(StatusPost post, List<Color> colors) {
    final bgStyle = post.backgroundStyle ?? 'solid';
    final bgColor = post.backgroundColor;

    if (bgStyle == 'none' || (bgStyle == 'solid' && bgColor == null)) {
      return IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors,
            ),
          ),
        ),
      );
    }

    if (bgStyle == 'gradient') {
      final base = bgColor != null
          ? Color(int.parse('FF${bgColor.substring(1)}', radix: 16))
          : colors.first;
      return IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [base, base.withValues(alpha: 0.6)],
            ),
          ),
        ),
      );
    }

    // solid color background
    if (bgStyle == 'solid' && bgColor != null) {
      final color = Color(int.parse('FF${bgColor.substring(1)}', radix: 16));
      return IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(color: color),
        ),
      );
    }

    // fallback
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
          ),
        ),
      ),
    );
  }
}

class _MediaUnavailable extends StatelessWidget {
  const _MediaUnavailable({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const IgnorePointer(
              child: Icon(
                Icons.broken_image_outlined,
                color: Colors.white70,
                size: 36,
              ),
            ),
            const SizedBox(height: 12),
            IgnorePointer(
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 15),
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: onRetry,
                child: const Text('Retry', style: TextStyle(color: Colors.white)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Full-screen video player for status video. Loops silently.
class _VideoPlayerWidget extends StatefulWidget {
  const _VideoPlayerWidget({required this.url, required this.fallback});
  final String url;
  final Widget fallback;

  @override
  State<_VideoPlayerWidget> createState() => _VideoPlayerWidgetState();
}

class _VideoPlayerWidgetState extends State<_VideoPlayerWidget> {
  VideoPlayerController? _controller;
  bool _ready = false;
  bool _failed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  void _initialize() {
    final generation = ++_generation;
    try {
      final previous = _controller;
      _controller = null;
      previous?.dispose();
      final uri = Uri.tryParse(widget.url);
      if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
        _fail(generation);
        return;
      }
      final controller = VideoPlayerController.networkUrl(uri);
      _controller = controller;
      if (mounted) setState(() {
        _ready = false;
        _failed = false;
      });
      controller
        ..setLooping(true)
        ..setVolume(0)
        ..initialize()
          .then((_) {
            if (!mounted || generation != _generation ||
                !identical(_controller, controller)) return;
            setState(() => _ready = true);
            // Autoplay muted and looping; the replay affordance below covers
            // browsers that block programmatic playback.
            unawaited(controller.play().catchError((_) {}));
          })
          .catchError((_) => _fail(generation, controller));
    } catch (_) {
      _fail(generation);
    }
  }

  void _fail(int generation, [Object? controller]) {
    if (!mounted || generation != _generation) return;
    if (controller != null && !identical(_controller, controller)) return;
    setState(() {
      _ready = false;
      _failed = true;
    });
  }

  @override
  void didUpdateWidget(covariant _VideoPlayerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _initialize();
  }

  @override
  void dispose() {
    _generation++;
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return _MediaUnavailable(
        message: 'This video could not be loaded.',
        onRetry: _initialize,
      );
    }
    if (!_ready || _controller == null) return widget.fallback;
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(child: VideoPlayer(_controller!)),
        Positioned.fill(
          child: Center(
            child: IconButton(
              icon: const Icon(Icons.replay, color: Colors.white, size: 48),
              onPressed: () {
                _controller?.seekTo(Duration.zero);
                _controller?.play();
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Full-screen audio player for status voice note. Loops silently.
class _AudioPlayerWidget extends StatefulWidget {
  const _AudioPlayerWidget({required this.url, required this.fallback});
  final String url;
  final Widget fallback;

  @override
  State<_AudioPlayerWidget> createState() => _AudioPlayerWidgetState();
}

class _AudioPlayerWidgetState extends State<_AudioPlayerWidget> {
  AudioPlayer? _player;
  bool _ready = false;
  bool _failed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  void _initialize() {
    final generation = ++_generation;
    try {
      final previous = _player;
      _player = null;
      previous?.dispose();
      final uri = Uri.tryParse(widget.url);
      if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
        _fail(generation);
        return;
      }
      final player = AudioPlayer();
      _player = player;
      if (mounted) setState(() {
        _ready = false;
        _failed = false;
      });
      player
        ..setReleaseMode(ReleaseMode.loop)
        ..setSourceUrl(widget.url)
          .then((_) {
            if (!mounted || generation != _generation ||
                !identical(_player, player)) return;
            setState(() => _ready = true);
            unawaited(player.resume().catchError((_) {}));
          })
          .catchError((_) => _fail(generation, player));
    } catch (_) {
      _fail(generation);
    }
  }

  void _fail(int generation, [Object? player]) {
    if (!mounted || generation != _generation) return;
    if (player != null && !identical(_player, player)) return;
    setState(() {
      _ready = false;
      _failed = true;
    });
  }

  @override
  void didUpdateWidget(covariant _AudioPlayerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _initialize();
  }

  @override
  void dispose() {
    _generation++;
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return _MediaUnavailable(
        message: 'This voice status could not be loaded.',
        onRetry: _initialize,
      );
    }
    if (!_ready) return widget.fallback;
    return Center(
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(32),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 24),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.replay, color: Colors.white, size: 32),
                  onPressed: () {
                    _player?.seek(Duration.zero);
                    _player?.play(UrlSource(widget.url));
                  },
                ),
                const SizedBox(width: 16),
                const IgnorePointer(
                  child: Text(
                    'Voice status · tap to replay',
                    style: TextStyle(color: Colors.white, fontSize: 16),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
