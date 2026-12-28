import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../models/post.dart';
import '../../navigation/app_destinations.dart';
import '../../routes/posts_routes.dart';
import '../../services/connection_monitor.dart';
import '../../services/posts.dart';
import '../../services/supabase.dart';
import '../../ui/errors.dart';
import '../../ui/motion.dart';
import '../../ui/states.dart';
import '../../widgets/responsive_app_shell.dart';
import '../posts_theme.dart';
import '../widgets/post_action_menu.dart';
import '../widgets/post_card.dart';
import 'comments_sheet.dart';
import 'post_share_sheet.dart';

/// Home feed of image posts with infinite keyset pagination, feed modes
/// (All / Following / For you / Saved), pull-to-refresh and reconnect reload.
///
/// Responsive contract:
///  - compact (<600) + tablet (<1024): single column, centered ~640, bottom nav
///  - desktop (>=1024): nav handled by the app shell; this screen renders the
///    feed column and is embedded in a two-column layout by the desktop router.
///
/// Reaction updates are local to each card; the feed does not rebuild the whole
/// list on a reaction (cards are keyed and self-managing).
enum PostsInitialTab { feed, saved }

enum _FeedTab { all, following, forYou, saved }

class _MediaResolution {
  const _MediaResolution(this.postId, this.urls, this.failedIndexes);

  final String postId;
  final List<String?> urls;
  final Set<int> failedIndexes;
}

class PostsFeedScreen extends StatefulWidget {
  const PostsFeedScreen({super.key, this.initialTab = PostsInitialTab.feed, this.embedded = false});

  final PostsInitialTab initialTab;
  final bool embedded;

  @override
  State<PostsFeedScreen> createState() => _PostsFeedScreenState();
}

class _PostsFeedScreenState extends State<PostsFeedScreen> {
  final List<BroPost> _posts = [];
  final Map<String, List<String?>> _urls = {};
  /// Media indexes whose signed URL resolution definitively failed.
  final Map<String, Set<int>> _failedMedia = <String, Set<int>>{};
  final ScrollController _scroll = ScrollController();
  DateTime? _cursor;
  BroPost? _cursorPost;
  int? _cursorScore;
  bool _loading = false;
  bool _hasMore = true;
  Object? _error;
  late _FeedTab _tab;
  static const int _pageSize = 10;

  /// Bumped on every full feed replacement so in-flight media-resolution
  /// completions from an older snapshot can't overwrite a newer one.
  int _feedGeneration = 0;
  bool _wasOnline = true;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab == PostsInitialTab.saved
        ? _FeedTab.saved
        : _FeedTab.all;
    _scroll.addListener(_onScroll);
    ConnectionMonitor.isOnline.addListener(_onConnectivityChanged);
    _loadFirst();
  }

  @override
  void didUpdateWidget(covariant PostsFeedScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      setState(() {
        _tab = widget.initialTab == PostsInitialTab.saved
            ? _FeedTab.saved
            : _FeedTab.all;
        _clearFeed();
      });
      _loadFirst();
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    ConnectionMonitor.isOnline.removeListener(_onConnectivityChanged);
    _scroll.dispose();
    super.dispose();
  }

  void _onConnectivityChanged() {
    final online = ConnectionMonitor.isOnline.value;
    if (online && !_wasOnline && mounted) {
      unawaitedFuture(_loadFirst());
    }
    _wasOnline = online;
  }

  void unawaitedFuture(Future<void> f) {
    f.catchError((Object e, StackTrace _) {
      debugPrint('PostsFeedScreen refresh failed: $e');
    });
  }

  void _onScroll() {
    if (_loading || !_hasMore || _cursor == null || !_scroll.hasClients) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 400) {
      _loadMore();
    }
  }

  String get _mode => switch (_tab) {
        _FeedTab.all => 'all',
        _FeedTab.following => 'following',
        _FeedTab.forYou => 'for_you',
        _FeedTab.saved => 'all',
      };

  DateTime? _cursorFor(BroPost post) => _tab == _FeedTab.saved
      ? (post.savedAt ?? post.createdAt)
      : post.createdAt;

  int? _scoreFor(BroPost post) => _tab == _FeedTab.forYou
      ? post.reactionCount * 2 + post.commentCount * 3
      : 0;

  Future<PostsPage> _fetchPage({
    DateTime? before,
    String? beforeId,
    int? beforeScore,
  }) =>
      switch (_tab) {
        _FeedTab.saved => PostsApi.fetchSaved(
            limit: _pageSize, before: before, beforeId: beforeId),
        _ => PostsApi.fetchFeed(
            limit: _pageSize,
            before: before,
            beforeId: beforeId,
            beforeScore: beforeScore,
            mode: _mode,
          ),
      };

  void _clearFeed() {
    _posts.clear();
    _urls.clear();
    _failedMedia.clear();
    _cursor = null;
    _cursorPost = null;
    _cursorScore = null;
    _hasMore = true;
    _error = null;
  }

  void _selectTab(_FeedTab tab) {
    if (tab == _tab) return;
    setState(() {
      _tab = tab;
      _clearFeed();
    });
    if (_scroll.hasClients) {
      _scroll.jumpTo(0);
    }
    _loadFirst();
  }

  Future<void> _loadFirst() async {
    if (!mounted) return;
    PostsApi.ensureCacheUser(_meId());
    final generation = ++_feedGeneration;
    setState(() {
      _error = null;
      _loading = true;
    });
    try {
      final page = await _fetchPage();
      if (!mounted || generation != _feedGeneration) return;
      setState(() {
        _posts
          ..clear()
          ..addAll(page.posts);
        _urls
          ..clear()
          ..addEntries(
              page.posts.map((p) => MapEntry(p.id, const <String?>[])));
        _failedMedia.clear();
        _cursorPost = page.posts.isNotEmpty ? page.posts.last : null;
        _cursor = _cursorPost == null ? null : _cursorFor(_cursorPost!);
        _cursorScore = _cursorPost == null ? null : _scoreFor(_cursorPost!);
        _hasMore = page.hasMore;
        _loading = false;
      });
      await _resolveUrls(page.posts, generation);
    } catch (e) {
      if (!mounted || generation != _feedGeneration) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (!mounted || _loading || !_hasMore || _cursor == null) return;
    final generation = _feedGeneration;
    final before = _cursor;
    final beforeId = _cursorPost?.id;
    final beforeScore = _cursorScore;
    setState(() => _loading = true);
    try {
      final page = await _fetchPage(
        before: before,
        beforeId: beforeId,
        beforeScore: beforeScore,
      );
      if (!mounted || generation != _feedGeneration) return;
      var added = 0;
      setState(() {
        final seen = _posts.map((p) => p.id).toSet();
        for (final p in page.posts) {
          if (seen.add(p.id)) {
            _posts.add(p);
            added++;
          }
        }
        for (final p in page.posts) {
          _urls.putIfAbsent(p.id, () => const <String?>[]);
        }
        _cursorPost = page.posts.isNotEmpty ? page.posts.last : _cursorPost;
        _cursor = _cursorPost == null ? null : _cursorFor(_cursorPost!);
        if (page.posts.isNotEmpty) _cursorScore = _scoreFor(page.posts.last);
        _hasMore = page.hasMore && page.posts.isNotEmpty && added > 0;
        _loading = false;
      });
      await _resolveUrls(page.posts, generation);
    } catch (e) {
      if (!mounted || generation != _feedGeneration) return;
      setState(() => _loading = false);
      _snack(friendlyErrorMessage(e, fallback: 'Could not load more posts.'));
    }
  }

  /// Resolves signed URLs for a page concurrently and commits the results in
  /// one frame. Stale completions are ignored after a feed replacement.
  Future<void> _resolveUrls(List<BroPost> posts, int generation) async {
    final pending = posts
        .where((p) => p.media.isNotEmpty && !(_urls[p.id]?.isNotEmpty ?? false))
        .toList();
    if (pending.isEmpty) return;
    final results = await Future.wait(pending.map((p) async {
      try {
        final resolved = await PostsApi.postMediaUrls(p.media);
        final urls = List<String?>.generate(
          p.media.length,
          (i) => i < resolved.length ? resolved[i] : null,
        );
        final failed = <int>{
          for (var i = 0; i < urls.length; i++)
            if (urls[i] == null || urls[i]!.isEmpty) i,
        };
        return _MediaResolution(p.id, urls, failed);
      } catch (e) {
        return _MediaResolution(
          p.id,
          List<String?>.filled(p.media.length, null),
          {for (var i = 0; i < p.media.length; i++) i},
        );
      }
    }));
    if (!mounted || generation != _feedGeneration) return;
    setState(() {
      for (final result in results) {
        _urls[result.postId] = result.urls;
        _failedMedia[result.postId] = result.failedIndexes;
      }
    });
  }

  void _openPost(BroPost post) {
    context.push(PostsRoutePaths.post(post.id), extra: post).then((result) {
      if (!mounted) return;
      if (result is BroPost) {
        final index = _posts.indexWhere((p) => p.id == result.id);
        if (index >= 0) {
          setState(() => _posts[index] = result);
        }
        return;
      }
      if (result == 'deleted' || result == 'hidden') {
        _removePost(post.id);
        return;
      }
      // A system-back/deep-link pop has no result; retain the old safe refresh.
      _loadFirst();
    });
  }

  void _openComposer() {
    context.push<String>(PostsRoutePaths.newPost).then((newId) {
      if (newId == null || !mounted) return;
      _snack('Post published');
      _loadFirst();
    });
  }

  void _openProfile(String userId) {
    context.push('/profile/$userId');
  }

  void _removePost(String postId) {
    if (!mounted) return;
    setState(() {
      _posts.removeWhere((p) => p.id == postId);
      _urls.remove(postId);
      _failedMedia.remove(postId);
    });
  }

  void _snack(String msg) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = Column(
        children: [
          const OfflineBanner(),
          _TabBar(tab: _tab, onChanged: _selectTab),
          Expanded(
            child: SkeletonHandoff(
              loading: _loading && _posts.isEmpty,
              skeleton: const _FeedSkeleton(),
              child: Builder(
                builder: (context) {
                if (_error != null && _posts.isEmpty) {
                  return AppErrorState(
                    title: "Posts didn't load",
                    detail: friendlyErrorMessage(_error,
                        fallback: 'Check your connection and try again.'),
                    onRetry: _loadFirst,
                  );
                }
                if (_posts.isEmpty && !_loading) {
                  return AppEmptyState(
                    icon: _tab == _FeedTab.saved
                        ? Icons.bookmark_border_outlined
                        : Icons.photo_library_outlined,
                    title: _tab == _FeedTab.saved
                        ? 'No saved posts'
                        : _tab == _FeedTab.following
                            ? 'No posts from people you follow'
                            : 'No posts yet',
                    subtitle: _tab == _FeedTab.saved
                        ? 'Bookmark posts to keep them here.'
                        : 'When friends share photos, they will show up here.',
                    action: _tab == _FeedTab.saved
                        ? null
                        : FilledButton.icon(
                            onPressed: _openComposer,
                            icon: const Icon(Icons.add),
                            label: const Text('Create a post'),
                          ),
                  );
                }
                return RefreshIndicator(
                  onRefresh: _loadFirst,
                  child: _FeedList(
                    controller: _scroll,
                    posts: _posts,
                    urls: _urls,
                    failedMedia: _failedMedia,
                    loading: _loading,
                    hasMore: _hasMore,
                    onLoadMore: _loadMore,
                    onOpenPost: _openPost,
                    onOpenProfile: _openProfile,
                    onReactionSettled: _onReactionSettled,
                    onOpenComments: _openComments,
                    onMore: _showMenu,
                    onShare: _share,
                    onSaveChanged: _onSaveChanged,
                  ),
                );
                },
              ),
            ),
          ),
        ],
      );
    if (widget.embedded) return content;
    return ResponsiveAppShell(
      title: 'Posts',
      navIndex: AppNav.posts,
      actions: [
        IconButton(tooltip: 'Create post', onPressed: _openComposer, icon: const Icon(Icons.add)),
      ],
      body: content,
      floatingActionButton: _FAB(onTap: _openComposer),
    );
  }

  String? _meId() {
    try {
      return Supa.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  void _showMenu(BroPost post) {
    PostActionMenu.show(
      context,
      post: post,
      currentUserId: _meId(),
      isSaved: post.viewerHasSaved,
      onSaveChanged: (saved) => _onSaveChanged(post, saved),
      onDeleted: () => _removePost(post.id),
      onHidden: () => _removePost(post.id),
      onChanged: () => setState(() {}),
    );
  }

  void _share(BroPost post) => PostShareSheet.show(context, post);

  void _onSaveChanged(BroPost post, bool saved) {
    final i = _posts.indexWhere((p) => p.id == post.id);
    if (i < 0 || !mounted) return;
    setState(() => _posts[i] = _posts[i].copyWith(viewerHasSaved: saved));
  }

  void _openComments(BroPost post) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => CommentsSheet(
        postId: post.id,
        initialCount: post.commentCount,
        currentUserId: _meId(),
        postOwnerId: post.userId,
        onOpenProfile: _openProfile,
        fetchPost: PostsApi.fetchPost,
        onCommentCountChanged: (count) {
          final i = _posts.indexWhere((p) => p.id == post.id);
          if (i < 0 || !mounted) return;
          setState(() {
            _posts[i] = _posts[i].copyWith(commentCount: count);
          });
        },
      ),
    );
  }

  void _onReactionSettled(BroPost post) {
    final i = _posts.indexWhere((p) => p.id == post.id);
    if (i == -1 || !mounted) return;
    final current = _posts[i];
    final updated = current.copyWith(
      reactionCount: post.reactionCount,
      myReaction: post.myReaction,
      clearMyReaction: post.myReaction == null,
      reactionBreakdown: post.reactionBreakdown,
    );
    setState(() {
      _posts[i] = updated;
    });
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.tab, required this.onChanged});

  final _FeedTab tab;
  final ValueChanged<_FeedTab> onChanged;

  @override
  Widget build(BuildContext context) {
    const tabs = [
      (_FeedTab.all, 'All'),
      (_FeedTab.following, 'Following'),
      (_FeedTab.forYou, 'For you'),
      (_FeedTab.saved, 'Saved'),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        border: Border(
            bottom: BorderSide(color: PostsTokens.hairline(context))),
      ),
      child: Row(
        children: [
          for (final (value, label) in tabs)
            Expanded(
              child: _TabButton(
                label: label,
                selected: tab == value,
                onTap: () => onChanged(value),
              ),
            ),
        ],
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = PostsTokens.accent(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                color: selected ? accent : PostsTokens.muted(context),
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            const SizedBox(height: 5),
            AnimatedContainer(
              duration: reduceMotionOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              height: 2.5,
              width: selected ? 32 : 0,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeedSkeleton extends StatelessWidget {
  const _FeedSkeleton();

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).colorScheme.surfaceContainerHighest
        .withValues(alpha: 0.4);
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: PostsTokens.feedMaxWidth),
          child: Column(
            children: [
              for (var i = 0; i < 2; i++) ...[
                Container(
                  margin: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 6),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: PostsTokens.surface(context),
                    borderRadius:
                        BorderRadius.circular(PostsTokens.cardRadius),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(radius: 20, backgroundColor: base),
                          const SizedBox(width: 10),
                          Container(
                              width: 120, height: 12,
                              decoration: BoxDecoration(
                                  color: base,
                                  borderRadius:
                                      BorderRadius.circular(6))),
                        ],
                      ),
                      const SizedBox(height: 10),
                      AspectRatio(
                        aspectRatio: PostsTokens.carouselAspectTarget,
                        child: Container(
                          decoration: BoxDecoration(
                              color: base,
                              borderRadius:
                                  BorderRadius.circular(12)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FeedList extends StatelessWidget {
  const _FeedList({
    required this.controller,
    required this.posts,
    required this.urls,
    required this.failedMedia,
    required this.loading,
    required this.hasMore,
    required this.onLoadMore,
    required this.onOpenPost,
    required this.onOpenProfile,
    required this.onReactionSettled,
    required this.onOpenComments,
    required this.onMore,
    required this.onShare,
    required this.onSaveChanged,
  });

  final ScrollController controller;
  final List<BroPost> posts;
  final Map<String, List<String?>> urls;
  final Map<String, Set<int>> failedMedia;
  final bool loading;
  final bool hasMore;
  final VoidCallback onLoadMore;
  final void Function(BroPost) onOpenPost;
  final ValueChanged<String> onOpenProfile;
  final void Function(BroPost) onReactionSettled;
  final void Function(BroPost) onOpenComments;
  final void Function(BroPost) onMore;
  final void Function(BroPost) onShare;
  final void Function(BroPost, bool) onSaveChanged;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final maxWidth = width >= 1024 ? 680.0 : 640.0;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: ListView.separated(
          controller: controller,
          physics: elasticScrollPhysics(context),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          itemCount: posts.length + 1,
          separatorBuilder: (_, __) => const SizedBox(height: 2),
          itemBuilder: (context, i) {
            if (i == posts.length) {
              return _LoadMore(
                loading: loading,
                hasMore: hasMore,
                onLoadMore: onLoadMore,
              );
            }
            final post = posts[i];
            final displayUrls = urls[post.id] ??
                List<String?>.filled(post.media.length, null);
            return PostCard(
              key: ValueKey(post.id),
              post: post,
              displayUrls: displayUrls,
              failedMediaIndexes: failedMedia[post.id] ?? const <int>{},
              currentUserId: _meId(),
              onOpenComments: () => onOpenComments(post),
              onReactionSettled: onReactionSettled,
              onOpenPost: () => onOpenPost(post),
              onOpenProfile: onOpenProfile,
              onMore: () => onMore(post),
              onShare: () => onShare(post),
              onSaveChanged: (saved) => onSaveChanged(post, saved),
            );
          },
        ),
      ),
    );
  }

  static String? _meId() {
    try {
      return Supa.currentUser?.id;
    } catch (_) {
      return null;
    }
  }
}

class _LoadMore extends StatelessWidget {
  const _LoadMore({
    required this.loading,
    required this.hasMore,
    required this.onLoadMore,
  });

  final bool loading;
  final bool hasMore;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: BroSpinner()),
      );
    }
    if (!hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text(
            "You're all caught up",
            style: TextStyle(color: PostsTokens.muted(context), fontSize: 12),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Center(
        // Show skeleton while build starts, then swap to button
        child: _BuildLoadMoreContent(
          onLoadMore: onLoadMore,
          hasMore: hasMore,
        ),
      ),
    );
  }
}

class _BuildLoadMoreContent extends StatelessWidget {
  const _BuildLoadMoreContent({
    required this.onLoadMore,
    required this.hasMore,
  });

  final VoidCallback onLoadMore;
  final bool hasMore;

  @override
  Widget build(BuildContext context) {
    if (!hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text(
            "You're all caught up",
            style: TextStyle(color: PostsTokens.muted(context), fontSize: 12),
          ),
        ),
      );
    }
    return _LoadMoreButton(onLoadMore: onLoadMore);
  }
}

class _LoadMoreButton extends StatelessWidget {
  const _LoadMoreButton({required this.onLoadMore});

  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: TextButton.icon(
          onPressed: onLoadMore,
          icon: const Icon(Icons.expand_more),
          label: const Text('Load more'),
        ),
      ),
    );
  }
}

class _FAB extends StatelessWidget {
  const _FAB({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FloatingActionButton(
      onPressed: onTap,
      tooltip: 'Create post',
      child: const Icon(Icons.add),
    );
  }
}
