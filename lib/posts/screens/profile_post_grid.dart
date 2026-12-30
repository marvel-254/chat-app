import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../models/post.dart';
import '../../services/posts.dart';
import '../../services/private_media_cache.dart';
import '../../ui/errors.dart';
import '../../ui/states.dart';
import '../../widgets/cached_image.dart';
import '../posts_theme.dart';

/// Profile Posts grid + count, backed by RLS-filtered `get_posts_feed`.
/// Private/only-me posts of the viewed user are visible only when the viewer
/// is that user (enforced by the database, not this widget).
class ProfilePostsGrid extends StatefulWidget {
  const ProfilePostsGrid({
    super.key,
    required this.userId,
    this.isMe = false,
    this.fetchPosts = PostsApi.fetchFeed,
    this.onOpenPost,
  });

  final String userId;
  final bool isMe;
  final Future<PostsPage> Function({
    int limit,
    DateTime? before,
    String? beforeId,
    String? forUserId,
    String mode,
  }) fetchPosts;
  final void Function(BroPost post)? onOpenPost;

  @override
  State<ProfilePostsGrid> createState() => _ProfilePostsGridState();
}

class _ProfilePostsGridState extends State<ProfilePostsGrid> {
  final List<BroPost> _posts = [];
  final Map<String, List<String?>> _urls = {};
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  DateTime? _cursor;
  String? _cursorId;
  int _generation = 0;
  Object? _error;

  static const int _pageSize = 18;

  @override
  void initState() {
    super.initState();
    _loadFirst();
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ProfilePostsGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) {
      setState(() {
        _posts.clear();
        _urls.clear();
        _cursor = null;
        _cursorId = null;
      });
      _loadFirst();
    }
  }

  Future<void> _loadFirst() async {
    if (!mounted) return;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _error = null;
    });
    try {
      final page = await widget.fetchPosts(
        limit: _pageSize,
        forUserId: widget.userId,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _posts
          ..clear()
          ..addAll(page.posts);
        _urls.clear();
        _updateCursor(page.posts);
        _hasMore = page.hasMore;
        _loading = false;
      });
      await _resolve(page.posts, generation);
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _updateCursor(List<BroPost> posts) {
    final last = posts.isEmpty ? null : posts.last;
    _cursor = last?.createdAt;
    _cursorId = last?.id;
  }

  Future<void> _loadMore() async {
    if (!mounted || _loadingMore || !_hasMore || _cursor == null ||
        _cursorId == null) return;
    final generation = _generation;
    final before = _cursor;
    final beforeId = _cursorId;
    setState(() => _loadingMore = true);
    try {
      final page = await widget.fetchPosts(
        limit: _pageSize,
        before: before,
        beforeId: beforeId,
        forUserId: widget.userId,
      );
      if (!mounted || generation != _generation) return;
      var added = 0;
      setState(() {
        final seen = _posts.map((p) => p.id).toSet();
        for (final p in page.posts) {
          if (seen.add(p.id)) {
            _posts.add(p);
            added++;
          }
        }
        if (page.posts.isNotEmpty) _updateCursor(page.posts);
        _hasMore = page.hasMore && page.posts.isNotEmpty && added > 0;
        _loadingMore = false;
      });
      await _resolve(page.posts, generation);
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() => _loadingMore = false);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
            content: Text(friendlyErrorMessage(e,
                fallback: "Couldn't load more posts.")),
            behavior: SnackBarBehavior.floating),
      );
    }
  }

  Future<void> _resolve(List<BroPost> posts, int generation) async {
    final pending = posts
        .where((p) => p.media.isNotEmpty && !(_urls[p.id]?.isNotEmpty ?? false))
        .toList();
    if (pending.isEmpty) return;
    final results = await Future.wait(pending.map((p) async {
      try {
        return await PostsApi.postMediaUrls(p.media);
      } catch (_) {
        return List<String?>.filled(p.media.length, null);
      }
    }));
    if (!mounted || generation != _generation) return;
    setState(() {
      for (var i = 0; i < pending.length; i++) {
        _urls[pending[i].id] = results[i];
      }
    });
  }

  void _open(BroPost post) {
    if (widget.onOpenPost != null) {
      widget.onOpenPost!(post);
      return;
    }
    context.push('/posts/${post.id}', extra: post);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 900 ? 4 : width >= 600 ? 3 : 2;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Posts${_posts.isNotEmpty ? ' (${_posts.length})' : ''}',
                style: TextStyle(
                  color: PostsTokens.text(context),
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (widget.isMe)
                TextButton.icon(
                  onPressed: () => context.push('/posts/saved'),
                  icon: const Icon(Icons.bookmark_border_outlined, size: 17),
                  label: const Text('Saved'),
                ),
              if (widget.isMe)
                IconButton(
                  tooltip: 'Create post',
                  onPressed: () async {
                    final newId = await context.push<String>('/posts/new');
                    if (newId != null && mounted) _loadFirst();
                  },
                  icon: const Icon(Icons.add_a_photo_outlined, size: 20),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: BroSpinner()),
            )
          else if (_error != null)
            AppErrorState(
              title: "Posts didn't load",
              detail: friendlyErrorMessage(_error),
              onRetry: _loadFirst,
            )
          else if (_posts.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  widget.isMe ? 'Share your first photo' : 'No posts yet',
                  style: TextStyle(
                      color: PostsTokens.muted(context), fontSize: 13),
                ),
              ),
            )
          else ...[
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              primary: false,
              itemCount: _posts.length + (_hasMore ? 1 : 0),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
              ),
              itemBuilder: (context, i) {
                if (i == _posts.length) {
                  return _loadingMore
                      ? const Center(child: BroSpinner())
                      : InkWell(
                          onTap: _loadMore,
                          child: const Center(
                              child: Icon(Icons.expand_more_outlined)),
                        );
                }
                final post = _posts[i];
                final url = _urls[post.id]?.first;
                return _GridTile(
                  post: post,
                  url: url,
                  cacheAccountId: PostsApi.currentUserId,
                  onTap: () => _open(post),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _GridTile extends StatelessWidget {
  const _GridTile({
    required this.post,
    required this.url,
    required this.cacheAccountId,
    required this.onTap,
  });

  final BroPost post;
  final String? url;
  final String? cacheAccountId;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final resolvedUrl = url;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            resolvedUrl == null
                ? ColoredBox(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: 0.6),
                    child: const Center(child: Icon(Icons.photo_outlined)),
                  )
                : CachedImage(
                    url: resolvedUrl,
                    fit: BoxFit.cover,
                    maxWidthDiskCache: 360,
                    memCacheWidth: 360,
                    cacheKey: post.media.isEmpty
                        ? null
                        : privateMediaCacheKey(
                            accountId: cacheAccountId,
                            bucket: 'post-media',
                            objectPath: post.media.first.path,
                            variant: 'thumb',
                          ),
                  ),
            if (post.media.length > 1)
              Positioned(
                top: 6,
                right: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 5, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.collections,
                          size: 12, color: Colors.white),
                      const SizedBox(width: 3),
                      Text('${post.media.length}',
                          style: const TextStyle(
                              color: Colors.white, fontSize: 10)),
                    ],
                  ),
                ),
              ),
            if (post.visibility != 'everyone')
              Positioned(
                bottom: 6,
                left: 6,
                child: Icon(
                  post.visibility == 'only_me'
                      ? Icons.lock_outline
                      : Icons.people_outline,
                  size: 14,
                  color: Colors.white.withValues(alpha: 0.9),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
