import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/post.dart';
import '../../screens/chat/widgets/avatar.dart';
import '../../services/supabase.dart';
import '../../ui/motion.dart';
import '../posts_theme.dart';

/// Post author row: avatar, display name (tappable → profile), optional follow
/// affordance, timestamp, and a post "more" menu. Author identity comes from
/// the denormalised `author` snapshot in [BroPost] so the feed never N+1s.
class PostHeader extends StatefulWidget {
  const PostHeader({
    super.key,
    required this.author,
    required this.postId,
    this.createdAt,
    this.showFollow = true,
    this.following,
    this.onTapProfile,
    this.onMore,
  });

  final PostAuthor author;
  final String postId;
  final DateTime? createdAt;
  final bool showFollow;
  final bool? following;
  final VoidCallback? onTapProfile;
  final VoidCallback? onMore;

  @override
  State<PostHeader> createState() => _PostHeaderState();
}

class _PostHeaderState extends State<PostHeader> {
  bool _following = false;
  bool _resolved = false;
  bool _busy = false;
  int _followOperation = 0;

  @override
  void initState() {
    super.initState();
    _following = widget.following ?? false;
    _resolved = widget.following != null;
    if (!_resolved && widget.showFollow) _resolveFollow();
  }

  @override
  void didUpdateWidget(covariant PostHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.author.id != widget.author.id ||
        oldWidget.following != widget.following) {
      _followOperation++;
      _busy = false;
      _following = widget.following ?? false;
      _resolved = widget.following != null;
      if (!_resolved && widget.showFollow) _resolveFollow();
    }
  }

  Future<void> _resolveFollow() async {
    final operation = ++_followOperation;
    final authorId = widget.author.id;
    try {
      final value = await Supa.isFollowing(authorId);
      if (!mounted || operation != _followOperation || _busy ||
          widget.author.id != authorId) return;
      setState(() {
        _following = value;
        _resolved = true;
      });
    } catch (_) {
      if (!mounted || operation != _followOperation ||
          widget.author.id != authorId) return;
      setState(() => _resolved = true);
    }
  }

  Future<void> _toggleFollow() async {
    if (_busy) return;
    final operation = ++_followOperation;
    final authorId = widget.author.id;
    setState(() => _busy = true);
    final next = !_following;
    setState(() => _following = next);
    try {
      await Supa.setFollowing(authorId, next);
    } catch (e) {
      if (!mounted || operation != _followOperation ||
          widget.author.id != authorId) return;
      setState(() => _following = !next);
      _snack("Couldn't update follow. Try again.");
    } finally {
      if (mounted && operation == _followOperation) {
        setState(() => _busy = false);
      }
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final muted = PostsTokens.muted(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 4),
      child: Row(
        children: [
          GestureDetector(
            onTap: widget.onTapProfile,
            child: Avatar(
              name: widget.author.label,
              size: 40,
              url: widget.author.avatarUrl,
              digitalConfig: widget.author.avatarConfig,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onTap: widget.onTapProfile,
                  child: Text(
                    widget.author.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: PostsTokens.text(context),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 1),
                Tooltip(
                  message: widget.createdAt == null
                      ? ''
                      : widget.createdAt!.toLocal().toString(),
                  child: Text(
                    widget.createdAt == null ? '' : _relative(widget.createdAt!),
                    style: TextStyle(color: muted, fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
          if (widget.showFollow && (_resolved || _busy))
            _FollowPill(
              following: _following,
              busy: _busy,
              onTap: _toggleFollow,
            ),
          if (widget.onMore != null)
            IconButton(
              tooltip: 'Post options',
              onPressed: widget.onMore,
              icon: const Icon(Icons.more_horiz),
              color: muted,
            ),
        ],
      ),
    );
  }

  static String _relative(DateTime dt) => postTimeAgo(dt, DateTime.now());
}

class _FollowPill extends StatelessWidget {
  const _FollowPill({
    required this.following,
    required this.busy,
    required this.onTap,
  });

  final bool following;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = PostsTokens.accent(context);
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: PressScale(
        onTap: busy ? null : onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: following
                ? Colors.transparent
                : accent.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: following
                  ? PostsTokens.hairline(context)
                  : accent.withValues(alpha: 0.4),
            ),
          ),
          child: Text(
            following ? 'Following' : 'Follow',
            style: TextStyle(
              color: following ? PostsTokens.muted(context) : accent,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
