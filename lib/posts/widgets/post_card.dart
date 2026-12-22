import 'package:flutter/material.dart';

import '../../models/post.dart';
import '../../services/connection_monitor.dart';
import '../../services/posts.dart';
import '../../ui/errors.dart';
import '../../ui/motion.dart';
import '../posts_theme.dart';
import 'post_header.dart';
import 'post_media_carousel.dart';
import 'reactions/reaction_button.dart';
import 'reactions/reaction_summary_sheet.dart';

/// A single image post card. Stateful so reaction/save toggles update only this
/// card (optimistic -> reconciled -> rollback), never the whole feed.
class PostCard extends StatefulWidget {
  const PostCard({
    super.key,
    required this.post,
    required this.displayUrls,
    this.mediaFailed = false,
    this.currentUserId,
    this.allowComments = true,
    this.showFollow = true,
    this.onOpenComments,
    this.onReactionSettled,
    this.onSaveChanged,
    this.onMore,
    this.onOpenPost,
    this.onOpenProfile,
    this.onShare,
  });

  final BroPost post;

  /// Signed display URLs aligned 1:1 with [post.media]. The feed resolves these
  /// once per page (memoised) so cards don't re-mint URLs on rebuild.
  final List<String?> displayUrls;

  /// True when this post's media resolution definitively failed; forwarded to
  /// the carousel so it shows a distinct "image unavailable" tile rather than
  /// a transient skeleton.
  final bool mediaFailed;
  final String? currentUserId;
  final bool allowComments;
  final bool showFollow;
  final VoidCallback? onOpenComments;
  final void Function(BroPost post)? onReactionSettled;
  final ValueChanged<bool>? onSaveChanged;
  final VoidCallback? onMore;
  final VoidCallback? onOpenPost;
  final ValueChanged<String>? onOpenProfile;
  final VoidCallback? onShare;

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> {
  late BroPost _post;
  bool _saveBusy = false;
  final GlobalKey<_EngagementState> _engagementKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _post = widget.post;
  }

  @override
  void didUpdateWidget(covariant PostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Reconcile when the feed's post changes materially; do not clobber local
    // optimistic reactions while an RPC is in flight.
    if (oldWidget.post.id != widget.post.id ||
        oldWidget.post.reactionCount != widget.post.reactionCount ||
        oldWidget.post.myReaction != widget.post.myReaction ||
        oldWidget.post.commentCount != widget.post.commentCount ||
        oldWidget.post.viewerHasSaved != widget.post.viewerHasSaved ||
        oldWidget.post.caption != widget.post.caption ||
        oldWidget.displayUrls.length != widget.displayUrls.length) {
      _post = widget.post;
    }
  }

  void _onReactionChanged(String? emoji, int count) {
    setState(() {
      _post = _post.copyWith(
        reactionCount: count,
        myReaction: emoji,
        clearMyReaction: emoji == null,
      );
    });
  }

  void _onReactionSettled(String? emoji, int count) {
    setState(() {
      _post = _post.copyWith(
        reactionCount: count,
        myReaction: emoji,
        clearMyReaction: emoji == null,
      );
    });
    widget.onReactionSettled?.call(_post);
  }

  Future<void> _toggleSave() async {
    if (_saveBusy) return;
    if (!ConnectionMonitor.isOnline.value) {
      _snack("You're offline — saves will work when you're back.");
      return;
    }
    final next = !_post.viewerHasSaved;
    setState(() {
      _saveBusy = true;
      _post = _post.copyWith(viewerHasSaved: next);
    });
    widget.onSaveChanged?.call(next);
    try {
      await PostsApi.toggleSave(_post.id, next);
      _snack(next ? 'Saved to your bookmarks' : 'Removed from saved');
    } catch (e) {
      setState(() => _post = _post.copyWith(viewerHasSaved: !next));
      widget.onSaveChanged?.call(!next);
      _snack(friendlyErrorMessage(e, fallback: "Couldn't update bookmark."));
    } finally {
      if (mounted) setState(() => _saveBusy = false);
    }
  }

  void _snack(String msg) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  void _openReactionSummary() {
    if (_post.reactionBreakdown.isEmpty && _post.reactionCount == 0) return;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => ReactionSummarySheet(postId: _post.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isOwn =
        widget.currentUserId != null && widget.currentUserId == _post.userId;
    final showFollow = widget.showFollow && !isOwn;
    return RepaintBoundary(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: PostsTokens.surface(context),
          borderRadius: BorderRadius.circular(PostsTokens.cardRadius),
          border: Border.all(color: PostsTokens.hairline(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PostHeader(
              author: _post.author,
              postId: _post.id,
              createdAt: _post.createdAt,
              showFollow: showFollow,
              following: _post.isFollowing,
              onTapProfile: () => widget.onOpenProfile?.call(_post.userId),
              onMore: widget.onMore,
            ),
            PostMediaCarousel(
              postId: _post.id,
              media: _post.media,
              displayUrls: widget.displayUrls,
              failed: widget.mediaFailed,
              onDoubleTapLove: () => _reactLove(),
              onTap: widget.onOpenPost,
              semanticBase: 'Post by ${_post.author.label}',
            ),
            if (_post.caption != null && _post.caption!.trim().isNotEmpty)
              _Caption(text: _post.caption!),
            if (_post.reactionBreakdown.isNotEmpty)
              _ReactionStrip(
                breakdown: _post.reactionBreakdown,
                onTap: _openReactionSummary,
              ),
            _Engagement(
              key: _engagementKey,
              post: _post,
              saveBusy: _saveBusy,
              onReactionChanged: _onReactionChanged,
              onReactionSettled: _onReactionSettled,
              onOpenComments: widget.onOpenComments,
              onToggleSave: _toggleSave,
              onShare: widget.onShare,
              onMore: widget.onMore,
            ),
          ],
        ),
      ),
    );
  }

  void _reactLove() {
    final next = _post.myReaction == '❤️' ? null : '❤️';
    _engagementKey.currentState?.reactWith(next);
  }
}

class _Caption extends StatelessWidget {
  const _Caption({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final trimmed = text.trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
      child: SelectableText(
        trimmed,
        style: TextStyle(
          color: PostsTokens.text(context),
          fontSize: 13.5,
          height: 1.35,
        ),
      ),
    );
  }
}

class _ReactionStrip extends StatelessWidget {
  const _ReactionStrip({
    required this.breakdown,
    required this.onTap,
  });

  final Map<String, int> breakdown;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final chips = breakdown.entries
        .where((e) => e.value > 0)
        .map((e) => '${e.key} ${e.value}')
        .toList()
      ..sort();
    if (chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: PressScale(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Theme.of(context)
                .colorScheme
                .surfaceContainerHighest
                .withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            chips.join('   '),
            style: TextStyle(
              color: PostsTokens.muted(context),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

/// Reaction + comments + share + save + options row.
class _Engagement extends StatefulWidget {
  const _Engagement({
    super.key,
    required this.post,
    required this.saveBusy,
    required this.onReactionChanged,
    required this.onReactionSettled,
    required this.onOpenComments,
    required this.onToggleSave,
    required this.onShare,
    required this.onMore,
  });

  final BroPost post;
  final bool saveBusy;
  final void Function(String? emoji, int count) onReactionChanged;
  final void Function(String? emoji, int count) onReactionSettled;
  final VoidCallback? onOpenComments;
  final VoidCallback onToggleSave;
  final VoidCallback? onShare;
  final VoidCallback? onMore;

  @override
  State<_Engagement> createState() => _EngagementState();
}

class _EngagementState extends State<_Engagement> {
  final GlobalKey<ReactionButtonState> _reactionKey = GlobalKey();

  void reactWith(String? emoji) {
    _reactionKey.currentState?.forceReact(emoji);
  }

  @override
  Widget build(BuildContext context) {
    final muted = PostsTokens.muted(context);
    final saved = widget.post.viewerHasSaved;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
      child: Row(
        children: [
          ReactionButton(
            key: _reactionKey,
            postId: widget.post.id,
            initial: widget.post.myReaction,
            count: widget.post.reactionCount,
            onChanged: widget.onReactionChanged,
            onSettled: widget.onReactionSettled,
          ),
          // Comment action is ALWAYS visible, even when the count is zero.
          IconButton(
            tooltip: 'Comments',
            visualDensity: VisualDensity.compact,
            onPressed: widget.onOpenComments,
            icon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.mode_comment_outlined, size: 20),
                if (widget.post.commentCount > 0) ...[
                  const SizedBox(width: 4),
                  Text(
                    '${widget.post.commentCount}',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ],
            ),
            color: muted,
          ),
          IconButton(
            tooltip: 'Share',
            visualDensity: VisualDensity.compact,
            onPressed: widget.onShare,
            icon: const Icon(Icons.send_outlined, size: 20),
            color: muted,
          ),
          const Spacer(),
          IconButton(
            tooltip: saved ? 'Remove bookmark' : 'Save post',
            visualDensity: VisualDensity.compact,
            onPressed: widget.saveBusy ? null : widget.onToggleSave,
            icon: Icon(
              saved ? Icons.bookmark : Icons.bookmark_border_outlined,
              size: 21,
            ),
            color: saved ? PostsTokens.accent(context) : muted,
          ),
          if (widget.onMore != null)
            IconButton(
              tooltip: 'More options',
              visualDensity: VisualDensity.compact,
              onPressed: widget.onMore,
              icon: const Icon(Icons.more_horiz, size: 21),
              color: muted,
            ),
        ],
      ),
    );
  }
}
