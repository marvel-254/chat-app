import 'package:flutter/material.dart';

import '../../models/post.dart';
import '../posts_theme.dart';
import 'post_header.dart';
import 'post_media_carousel.dart';
import 'reactions/reaction_button.dart';

/// A single image post card. Stateful so reaction toggles update only this
/// card (optimistic → reconciled → rollback), never the whole feed.
class PostCard extends StatefulWidget {
  const PostCard({
    super.key,
    required this.post,
    required this.displayUrls,
    this.mediaFailed = false,
    this.allowComments = true,
    this.onOpenComments,
    this.onReactionSettled,
    this.onMore,
    this.onOpenPost,
  });

  final BroPost post;

  /// Signed display URLs aligned 1:1 with [post.media]. The feed resolves these
  /// once per page (memoised) so cards don't re-mint URLs on rebuild.
  final List<String?> displayUrls;

  /// True when this post's media resolution definitively failed; forwarded to
  /// the carousel so it shows a distinct "image unavailable" tile rather than
  /// a transient skeleton.
  final bool mediaFailed;

  final bool allowComments;
  final VoidCallback? onOpenComments;
  final void Function(BroPost post)? onReactionSettled;
  final VoidCallback? onMore;

  /// Opens the post detail (e.g. when the image is tapped). The feed supplies
  /// its navigator; the card itself stays presentation-only otherwise.
  final VoidCallback? onOpenPost;

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> {
  late BroPost _post;
  final GlobalKey<_EngagementState> _engagementKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _post = widget.post;
  }

  @override
  void didUpdateWidget(covariant PostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post.id != widget.post.id ||
        oldWidget.post.reactionCount != widget.post.reactionCount ||
        oldWidget.displayUrls.length != widget.displayUrls.length) {
      _post = widget.post;
    }
  }

  void _onReactionChanged(String? emoji, int count) {
    setState(() {
      _post = _post.copyWith(reactionCount: count,
          myReaction: emoji, clearMyReaction: emoji == null);
    });
  }

  void _onReactionSettled(String? emoji, int count) {
    setState(() {
      _post = _post.copyWith(reactionCount: count,
          myReaction: emoji, clearMyReaction: emoji == null);
    });
    widget.onReactionSettled?.call(_post);
  }

  @override
  Widget build(BuildContext context) {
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
              onTapProfile: () => _goProfile(_post.author.id),
              onMore: widget.onMore,
            ),
            PostMediaCarousel(
              postId: _post.id,
              media: _post.media,
              displayUrls: widget.displayUrls,
              failed: widget.mediaFailed,
              onDoubleTapLove: () => _reactLove(),
              onTap: () =>
                  widget.onOpenPost != null
                      ? widget.onOpenPost!()
                      : _openPost(),
            ),
            if (_post.caption != null && _post.caption!.trim().isNotEmpty)
              _Caption(text: _post.caption!),
            _Engagement(
              key: _engagementKey,
              post: _post,
              onReactionChanged: _onReactionChanged,
              onReactionSettled: _onReactionSettled,
              onOpenComments: widget.onOpenComments,
              onMore: widget.onMore,
            ),
          ],
        ),
      ),
    );
  }

  void _reactLove() {
    // Double-tap Love: switch to Love (or remove if already Love).
    final next = _post.myReaction == '❤️' ? null : '❤️';
    _engagementKey.currentState?.reactWith(next);
  }

  void _openPost() {
    // Prefer the caller-provided navigation (feed passes its router); otherwise
    // the card stays presentation-only.
    widget.onOpenPost?.call();
  }

  void _goProfile(String userId) {
    // Feed owns navigation; card stays presentation-only.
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

/// Reaction + comment row. Owns the [ReactionButton] and exposes a
/// `reactWith` handle used by the card's double-tap and the summary sheet.
class _Engagement extends StatefulWidget {
  const _Engagement({
    super.key,
    required this.post,
    required this.onReactionChanged,
    required this.onReactionSettled,
    required this.onOpenComments,
    required this.onMore,
  });

  final BroPost post;
  final void Function(String? emoji, int count) onReactionChanged;
  final void Function(String? emoji, int count) onReactionSettled;
  final VoidCallback? onOpenComments;
  final VoidCallback? onMore;

  @override
  State<_Engagement> createState() => _EngagementState();
}

class _EngagementState extends State<_Engagement> {
  final GlobalKey<ReactionButtonState> _reactionKey = GlobalKey<ReactionButtonState>();

  void reactWith(String? emoji) {
    final state = _reactionKey.currentState;
    state?.forceReact(emoji);
  }

  @override
  Widget build(BuildContext context) {
    final muted = PostsTokens.muted(context);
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
          const SizedBox(width: 4),
          if (widget.post.commentCount > 0)
            TextButton.icon(
              onPressed: widget.onOpenComments,
              icon: const Icon(Icons.mode_comment_outlined, size: 20),
              label: Text('${widget.post.commentCount}'),
              style: TextButton.styleFrom(foregroundColor: muted),
            ),
          const Spacer(),
          if (widget.onMore != null)
            IconButton(
              tooltip: 'More',
              onPressed: widget.onMore,
              icon: const Icon(Icons.bookmark_border_outlined),
              color: muted,
            ),
        ],
      ),
    );
  }
}

/// Testable state accessor for the reaction button so the card can drive a
/// double-tap Love without reaching into private fields.
