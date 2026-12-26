import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../models/post.dart';
import '../../services/supabase.dart';
import '../../services/posts.dart';
import '../../ui/errors.dart';
import '../../ui/states.dart';
import '../../widgets/notification_action.dart';
import '../../navigation/navigation_controller.dart';
import '../posts_theme.dart';
import '../widgets/post_action_menu.dart';
import '../widgets/post_card.dart';
import 'comments_sheet.dart';
import 'post_share_sheet.dart';

/// Single post detail. On narrow screens it is the post + a comments bottom
/// sheet; on wide screens it becomes a two-column (post | comments side panel)
/// layout. Accepts an optional preloaded post (route extra) to avoid a refetch
/// on deep link; otherwise fetches via [PostsApi.fetchPost].
class PostDetailScreen extends StatefulWidget {
  const PostDetailScreen({super.key, required this.postId, this.initialPost});

  final String postId;
  final BroPost? initialPost;

  @override
  State<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends State<PostDetailScreen> {
  BroPost? _post;
  List<String?> _urls = const [];
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _post = widget.initialPost;
    _loading = _post == null;
    if (_post != null) {
      _resolveInitial();
    } else {
      _load();
    }
  }

  Future<void> _resolveInitial() async {
    final post = _post;
    if (post == null) return;
    try {
      final urls = await PostsApi.postMediaUrls(post.media, thumbnail: false);
      if (!mounted) return;
      setState(() => _urls = urls);
    } catch (_) {
      // Media URL resolution is best-effort: the carousel falls back to a
      // skeleton per item, so never crash the detail screen.
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final post = await PostsApi.fetchPost(widget.postId);
      if (!mounted) return;
      final urls = post == null
          ? const <String?>[]
          : await PostsApi.postMediaUrls(post.media, thumbnail: false);
      if (!mounted) return;
      setState(() {
        _post = post;
        _urls = urls;
        _loading = false;
        _error = post == null ? 'Post not found' : null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _refresh() async {
    final post = await PostsApi.fetchPost(widget.postId);
    if (!mounted) return;
    List<String?> urls;
    if (post == null) {
      urls = const <String?>[];
    } else {
      try {
        urls = await PostsApi.postMediaUrls(post.media, thumbnail: false);
      } catch (_) {
        urls = _urls;
      }
    }
    if (!mounted) return;
    setState(() {
      _post = post;
      _urls = urls;
      _error = post == null ? 'Post not found' : null;
    });
  }

  String? _meId() {
    try {
      return Supa.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  void _openProfile(String uid) => context.push('/profile/$uid');

  void _showComments(BroPost post) {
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
        onCommentCountChanged: (count) {
          final current = _post;
          if (current == null || !mounted) return;
          setState(() => _post = current.copyWith(commentCount: count));
        },
      ),
    );
  }

  void _showMenu(BroPost post) {
    PostActionMenu.show(
      context,
      post: post,
      currentUserId: _meId(),
      isSaved: post.viewerHasSaved,
      onSaveChanged: (saved) => setState(
          () => _post = post.copyWith(viewerHasSaved: saved)),
      onDeleted: () => Navigator.of(context).pop('deleted'),
      onHidden: () => Navigator.of(context).pop('hidden'),
      onChanged: () => setState(() {}),
    );
  }

  void _share(BroPost post) => PostShareSheet.show(context, post);

  void _onReactionSettled(BroPost post) {
    if (!mounted) return;
    setState(() => _post = post);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1024;
    final post = _post;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Post'),
        actions: [
          const NotificationAction(),
          if (post != null)
            IconButton(
              tooltip: 'More options',
              onPressed: () => _showMenu(post),
              icon: const Icon(Icons.more_horiz),
            ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            icon: const Icon(Icons.arrow_back_ios),
            tooltip: 'Back to Posts',
            onPressed: () => NavigationController.backTo(context, '/posts'),
          ),
        ],
      ),
      body: Column(
        children: [
          const OfflineBanner(),
          Expanded(
            child: Builder(builder: (context) {
              if (_loading) return const AppLoader();
              if (_error != null || post == null) {
                return AppErrorState(
                  title: 'Post unavailable',
                  detail: friendlyErrorMessage(_error,
                      fallback: "It may have been removed or isn't visible to you."),
                  onRetry: _load,
                );
              }
              return _content(wide, post);
            }),
          ),
        ],
      ),
    );
  }

  Widget _content(bool wide, BroPost post) {
    final card = PostCard(
      post: post,
      displayUrls: _urls,
      currentUserId: _meId(),
      showFollow: true,
      onReactionSettled: _onReactionSettled,
      onOpenComments: () => _showComments(post),
      onOpenProfile: _openProfile,
      onMore: () => _showMenu(post),
      onShare: () => _share(post),
      onSaveChanged: (saved) =>
          setState(() => _post = post.copyWith(viewerHasSaved: saved)),
    );
    if (!wide) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: PostsTokens.feedMaxWidth),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              card,
              Padding(
                padding: const EdgeInsets.all(16),
                child: OutlinedButton.icon(
                  onPressed: () => _showComments(post),
                  icon: const Icon(Icons.mode_comment_outlined),
                  label: Text('${post.commentCount} comments'),
                ),
              ),
            ],
          ),
        ),
      );
    }
    // Wide: two-column detail with a real embedded comments side panel.
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: PostsTokens.detailMaxWidth),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 3,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: card,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 2,
              child: Container(
                decoration: BoxDecoration(
                  color: PostsTokens.surface(context),
                  borderRadius:
                      BorderRadius.circular(PostsTokens.cardRadius),
                  border: Border.all(color: PostsTokens.hairline(context)),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                      child: Text(
                        'Comments (${post.commentCount})',
                        style: TextStyle(
                          color: PostsTokens.text(context),
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Expanded(
                      child: CommentsSheet(
                        postId: post.id,
                        initialCount: post.commentCount,
                        currentUserId: _meId(),
                        postOwnerId: post.userId,
                        embedded: true,
                        onOpenProfile: _openProfile,
                        onCommentCountChanged: (count) {
                          final current = _post;
                          if (current == null || !mounted) return;
                          setState(
                              () => _post = current.copyWith(commentCount: count));
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
