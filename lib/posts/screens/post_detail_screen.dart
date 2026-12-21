import 'package:flutter/material.dart';

import '../../models/post.dart';
import '../../services/supabase.dart';
import '../../services/posts.dart';
import '../../ui/errors.dart';
import '../../ui/states.dart';
import '../posts_theme.dart';
import '../widgets/post_card.dart';
import 'comments_sheet.dart';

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
    // Loading only applies when there is no preloaded post; the LCD remains
    // 'false' for the preloaded path so the content renders immediately.
    _loading = _post == null;
    if (_post != null) {
      // Preloaded from the feed: resolve media URLs so the carousel renders
      // immediately instead of showing skeletons.
      _resolveInitial();
    } else {
      _load();
    }
  }

  Future<void> _resolveInitial() async {
    final post = _post;
    if (post == null) return;
    try {
      final urls = await PostsApi.postMediaUrls(post.media);
      if (!mounted) return;
      setState(() => _urls = urls);
    } catch (_) {
      // Media URL resolution is best-effort: if it fails the carousel still
      // renders (it falls back to placeholder/skeleton per item), so we keep
      // the already-visible content and never crash the detail screen.
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final post = await PostsApi.fetchPost(widget.postId);
      if (!mounted) return;
      final urls = post == null ? const <String?>[] : await PostsApi.postMediaUrls(post.media);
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
    // Re-resolve media for the freshly fetched post so a refresh never shows
    // new text/caption paired with the previous version's cached photos.
    List<String?> urls;
    if (post == null) {
      urls = const <String?>[];
    } else {
      try {
        urls = await PostsApi.postMediaUrls(post.media);
      } catch (_) {
        urls = _urls; // keep the last known-good URLs on a signing failure
      }
    }
    if (!mounted) return;
    setState(() {
      _post = post;
      _urls = urls;
      _error = post == null ? 'Post not found' : null;
    });
  }

  void _showComments(BroPost post) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => CommentsSheet(
        postId: post.id,
        initialCount: post.commentCount,
        currentUserId: _meId(),
        // Reconcile the loaded post's count after a successful submission.
        onCommentCountChanged: (count) {
          final current = _post;
          if (current == null || !mounted) return;
          setState(() => _post = current.copyWith(commentCount: count));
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

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1024;
    final post = _post;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Post'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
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
                      fallback: 'It may have been removed or isn’t visible to you.'),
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
    if (!wide) {
      // Narrow: scrollable post + comments button opening a bottom sheet.
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: PostsTokens.feedMaxWidth),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              PostCard(
                post: post,
                displayUrls: _urls,
                allowComments: true,
                onOpenComments: () => _showComments(post),
              ),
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
    // Wide: two-column detail (post | comments side panel).
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: PostsTokens.detailMaxWidth),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              // Scrollable so on short desktop windows (or long captions) the
              // image and lower engagement controls stay reachable.
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: PostCard(
                  post: post,
                  displayUrls: _urls,
                  allowComments: true,
                  onOpenComments: () => _showComments(post),
                ),
              ),
            ),
            const SizedBox(width: 16),
            const Expanded(
              flex: 2,
              child: _CommentsPanelPlaceholder(),
            ),
          ],
        ),
      ),
    );
  }
}

/// Placeholder for the desktop comments side panel; the full static panel is
/// wired in the desktop screen where the discovery rail lives.
class _CommentsPanelPlaceholder extends StatelessWidget {
  const _CommentsPanelPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Comments',
            style: TextStyle(
              color: PostsTokens.text(context),
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Container(
            width: double.infinity,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: PostsTokens.surface(context).withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(PostsTokens.cardRadius),
              border: Border.all(color: PostsTokens.hairline(context)),
            ),
            child: Text(
              'Comments open in a sheet.\n(Hook wired by desktop screen.)',
              textAlign: TextAlign.center,
              style: TextStyle(color: PostsTokens.muted(context), fontSize: 13),
            ),
          ),
        ),
      ],
    );
  }
}
