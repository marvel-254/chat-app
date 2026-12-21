import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';

import '../../models/post.dart';
import '../../routes/posts_routes.dart';
import '../../services/supabase.dart';
import '../../services/posts.dart';
import '../../ui/errors.dart';
import '../../ui/states.dart';
import '../posts_theme.dart';
import '../widgets/post_card.dart';
import 'comments_sheet.dart';

/// Home feed of image posts with infinite cursor pagination.
///
/// Responsive contract:
///  - compact (<600) + tablet (<1024): single column, centered ~640, bottom nav
///  - desktop (>=1024): nav handled by the app shell; this screen renders the
///    feed column and is embedded in a two-column layout by the desktop router.
///
/// Reaction updates are local to each card; the feed does not rebuild the whole
/// list on a reaction (cards are keyed and self-managing).
class PostsFeedScreen extends StatefulWidget {
  const PostsFeedScreen({super.key});

  @override
  State<PostsFeedScreen> createState() => _PostsFeedScreenState();
}

class _PostsFeedScreenState extends State<PostsFeedScreen> {
  final List<BroPost> _posts = [];
  final Map<String, List<String?>> _urls = {};
  /// Posts whose media resolution definitively failed (vs still loading).
  final Set<String> _failedPosts = <String>{};
  DateTime? _cursor;
  bool _loading = false;
  bool _hasMore = true;
  Object? _error;
  static const int _pageSize = 10;

  @override
  void initState() {
    super.initState();
    _loadFirst();
  }

  /// Bumped on every full feed replacement so in-flight media-resolution
  /// completions from an older snapshot can't overwrite a newer one.
  int _feedGeneration = 0;

  Future<void> _loadFirst() async {
    final generation = ++_feedGeneration;
    setState(() {
      _error = null;
      _loading = true;
    });
    try {
      final page = await PostsApi.fetchFeed(limit: _pageSize);
      if (!mounted) return;
      setState(() {
        _posts
          ..clear()
          ..addAll(page.posts);
        _urls
          ..clear()
          ..addEntries(
              page.posts.map((p) => MapEntry(p.id, const <String?>[])));
        _failedPosts
          ..clear()
          ..removeWhere((id) => !page.posts.any((p) => p.id == id));
        _cursor = page.posts.isNotEmpty ? page.posts.last.createdAt : null;
        _hasMore = page.hasMore;
        _loading = false;
      });
      await _resolveUrls(page.posts, generation);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore || _cursor == null) return;
    setState(() => _loading = true);
    try {
      final page = await PostsApi.fetchFeed(
        limit: _pageSize,
        before: _cursor,
      );
      if (!mounted) return;
      setState(() {
        final seen = _posts.map((p) => p.id).toSet();
        for (final p in page.posts) {
          if (!seen.contains(p.id)) _posts.add(p);
        }
        for (final p in page.posts) {
          _urls.putIfAbsent(p.id, () => const <String?>[]);
        }
        _cursor = page.posts.isNotEmpty ? page.posts.last.createdAt : null;
        _hasMore = page.hasMore;
        _loading = false;
      });
      await _resolveUrls(page.posts, _feedGeneration);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _snack(friendlyErrorMessage(e, fallback: 'Could not load more posts.'));
    }
  }

  /// Resolves signed URLs for a page and stores them per post id. Writes are
  /// skipped when the feed has since been replaced (generation mismatch) so a
  /// slow completion from an older snapshot can't overwrite a newer one.
  Future<void> _resolveUrls(List<BroPost> posts, int generation) async {
    for (final p in posts) {
      if (_urls[p.id]?.isNotEmpty ?? false) continue;
      try {
        final urls = await PostsApi.postMediaUrls(p.media);
        if (!mounted || generation != _feedGeneration) return;
        setState(() => _urls[p.id] = urls);
      } catch (e) {
        // One unresolvable image must not blank the rest of the feed: leave
        // this post's urls empty so it renders its placeholder and the other
        // posts on the page still display.
        if (!mounted) return;
        setState(() {
          _urls[p.id] = const <String?>[];
          _failedPosts.add(p.id);
        });
      }
    }
  }

  void _openPost(BroPost post) {
    context.push(PostsRoutePaths.post(post.id));
  }

  void _openComposer() {
    // Await the composer: on successful publication it returns the new post
    // id, and we reload the first page so the new post appears (a returned
    // null / dismissal leaves the current feed intact).
    context.push<String>(PostsRoutePaths.newPost).then((newId) {
      if (newId == null || !mounted) return;
      _loadFirst();
    });
  }

  void _snack(String msg) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Posts'),
        actions: [
          IconButton(
            tooltip: 'Create post',
            onPressed: _openComposer,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: Column(
        children: [
          const OfflineBanner(),
          Expanded(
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
                    icon: Icons.photo_library_outlined,
                    title: 'No posts yet',
                    subtitle: 'When friends share photos, they will show up here.',
                    action: FilledButton.icon(
                      onPressed: _openComposer,
                      icon: const Icon(Icons.add),
                      label: const Text('Create a post'),
                    ),
                  );
                }
                return _FeedList(
                  posts: _posts,
                  urls: _urls,
                  failedPosts: _failedPosts,
                  loading: _loading,
                  hasMore: _hasMore,
                  onLoadMore: _loadMore,
                  onOpenPost: _openPost,
                  onReactionSettled: _onReactionSettled,
                  onOpenComments: _openComments,
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: _FAB(onTap: _openComposer),
    );
  }

  void _openComments(BroPost post) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => CommentsSheet(
        postId: post.id,
        initialCount: post.commentCount,
        currentUserId: _meId(),
        // Reconcile the feed's copy of the post so the count reflects a
        // successful submission without waiting for a reload.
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

  String? _meId() {
    try {
      return Supa.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  void _onReactionSettled(BroPost post) {
    // Merge only the reaction fields the server just confirmed into the current
    // row, so a settled reaction can't clobber newer fields (caption/media/
    // counts) that a concurrent reload may have replaced.
    final i = _posts.indexWhere((p) => p.id == post.id);
    if (i == -1) return;
    final current = _posts[i];
    final updated = current.copyWith(
      reactionCount: post.reactionCount,
      myReaction: post.myReaction,
    );
    setState(() {
      _posts[i] = updated;
    });
  }
}

class _FeedList extends StatelessWidget {
  const _FeedList({
    required this.posts,
    required this.urls,
    required this.failedPosts,
    required this.loading,
    required this.hasMore,
    required this.onLoadMore,
    required this.onOpenPost,
    required this.onReactionSettled,
    required this.onOpenComments,
  });

  final List<BroPost> posts;
  final Map<String, List<String?>> urls;
  final Set<String> failedPosts;
  final bool loading;
  final bool hasMore;
  final VoidCallback onLoadMore;
  final ValueChanged<BroPost> onOpenPost;
  final void Function(BroPost) onReactionSettled;
  final void Function(BroPost) onOpenComments;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final maxWidth = width >= 1024 ? 680.0 : 640.0;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: ListView.separated(
          physics: const AlwaysScrollableScrollPhysics(),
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
              mediaFailed: failedPosts.contains(post.id),
              onOpenComments: () => onOpenComments(post),
              onReactionSettled: onReactionSettled,
              onOpenPost: () => onOpenPost(post),
              onMore: () {},
            );
          },
        ),
      ),
    );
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
