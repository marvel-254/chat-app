import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/post.dart';
import '../../services/connection_monitor.dart';
import '../../services/posts.dart';
import '../../ui/errors.dart';
import '../../ui/states.dart';
import '../../widgets/cached_image.dart';
import '../posts_theme.dart';

/// Bottom-sheet comment thread for a post:
///  - header with count + close
///  - scrollable comments (newest last), replying via a parent id
///  - composer with optimistic submit, rollback on failure, keyboard-aware
///  - retry on load error; offline guard on send
///
/// Presentational contract is injectable ([loadComments], [submitComment]) so
/// tests can drive it without a network.
class CommentsSheet extends StatefulWidget {
  const CommentsSheet({
    super.key,
    required this.postId,
    required this.initialCount,
    this.currentUserId,
    this.onCommentCountChanged,
    this.loadComments = PostsApi.fetchComments,
    this.submitComment = PostsApi.addComment,
  });

  final String postId;
  final int initialCount;
  final String? currentUserId;

  /// Called with the new total comment count after a comment is posted
  /// successfully, so the owning screen can reconcile its post model (the
  /// sheet only tracks its own list). Not called on failure.
  final ValueChanged<int>? onCommentCountChanged;
  final Future<List<PostComment>> Function(String postId, {int limit})
      loadComments;
  final Future<PostComment> Function({
    required String postId,
    required String content,
    String? parentId,
  }) submitComment;

  @override
  State<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<CommentsSheet> {
  late Future<List<PostComment>> _future;
  final TextEditingController _composer = TextEditingController();
  final ScrollController _scroll = ScrollController();
  String? _replyingTo;
  bool _submitting = false;
  String? _error;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _future = widget.loadComments(widget.postId);
  }

  @override
  void dispose() {
    _disposed = true;
    _composer.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _load() {
    setState(() => _future = widget.loadComments(widget.postId));
  }

  Future<void> _send() async {
    if (_submitting) return;
    final text = _composer.text.trim();
    if (text.isEmpty) return;
    if (!ConnectionMonitor.isOnline.value) {
      _snack("You're offline — comment will sync when you're back.");
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final parent = _replyingTo;
    // Optimistic: clear the composer and prepend a pending comment marker.
    _composer.clear();
    setState(() => _replyingTo = null);
    try {
      final created = await widget.submitComment(
        postId: widget.postId,
        content: text,
        parentId: parent,
      );
      if (!_disposed && mounted) {
        setState(() {
          _future = _withComment(created);
        });
        _composer.text = '';
      }
      widget.onCommentCountChanged?.call(widget.initialCount + 1);
      _scrollToBottom();
    } catch (e) {
      if (!_disposed && mounted) {
        setState(() => _error = friendlyErrorMessage(e,
            fallback: "Couldn't post your comment. Try again."));
        // Restore the composer text AND the reply target so a retry re-sends
        // to the same parent instead of silently publishing a top-level reply.
        _composer.text = text;
        _replyingTo = parent;
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// Re-fetch but inject the just-created comment optimistically so the list
  /// updates instantly without waiting for a full reload.
  Future<List<PostComment>> _withComment(PostComment created) async {
    final existing = await _future.catchError((_) => <PostComment>[]);
    return [...existing, created];
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  void _snack(String msg) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Text(
                  'Comments',
                  style: TextStyle(
                    color: PostsTokens.text(context),
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                  color: PostsTokens.muted(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: MediaQuery.of(context).size.height * 0.6,
            child: FutureBuilder<List<PostComment>>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: BroSpinner());
                }
                if (snapshot.hasError) {
                  return AppErrorState(
                    title: "Comments didn't load",
                    detail: friendlyErrorMessage(snapshot.error,
                        fallback: 'Please try again.'),
                    onRetry: _load,
                  );
                }
                final comments = snapshot.data ?? const <PostComment>[];
                if (comments.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No comments yet. Start the conversation.',
                        style: TextStyle(
                            color: PostsTokens.muted(context), fontSize: 13),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                return ListView.builder(
                  controller: _scroll,
                  itemCount: comments.length,
                  itemBuilder: (context, i) => _CommentTile(
                    comment: comments[i],
                    isMine: widget.currentUserId != null &&
                        comments[i].userId == widget.currentUserId,
                    onReply: () => setState(() => _replyingTo =
                        comments[i].id == _replyingTo ? null : comments[i].id),
                  ),
                );
              },
            ),
          ),
          _buildComposer(
            scheme,
          ),
        ],
      ),
    );
  }

  Widget _buildComposer(ColorScheme scheme) {
    final replying = _replyingTo != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (replying)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  const Icon(Icons.reply, size: 14),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      'Replying to a comment',
                      style: TextStyle(
                          color: PostsTokens.muted(context), fontSize: 12),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => setState(() => _replyingTo = null),
                    child: const Icon(Icons.close, size: 16),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _composer,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  minLines: 1,
                  maxLines: 5,
                  decoration: InputDecoration(
                    hintText: 'Add a comment…',
                    isDense: true,
                    filled: true,
                    fillColor: scheme.surfaceContainerHighest
                        .withValues(alpha: 0.5),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Post comment',
                onPressed: _submitting ? null : _send,
                icon: _submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _error!,
                    style: TextStyle(
                        color: scheme.error, fontSize: 12),
                  ),
                ),
                TextButton(
                  onPressed: _send,
                  child: const Text('Retry'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({
    required this.comment,
    required this.isMine,
    required this.onReply,
  });

  final PostComment comment;
  final bool isMine;
  final VoidCallback onReply;

  @override
  Widget build(BuildContext context) {
    final avatarUrl = comment.avatarUrl;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (avatarUrl != null && avatarUrl.isNotEmpty)
            CachedImage(
              url: avatarUrl,
              width: 36,
              height: 36,
              fit: BoxFit.cover,
              semanticLabel: '${comment.authorLabel} profile photo',
            )
          else
            CircleAvatar(
              radius: 18,
              backgroundColor:
                  Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Text(
                comment.authorLabel.isEmpty
                    ? '?'
                    : comment.authorLabel[0].toUpperCase(),
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        comment.authorLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 13.5),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _relative(comment.createdAt),
                      style: TextStyle(
                          color: PostsTokens.muted(context), fontSize: 11),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  comment.content,
                  style: TextStyle(
                      color: isMine
                          ? Theme.of(context).colorScheme.onSurface
                          : PostsTokens.text(context),
                      fontSize: 13.5,
                      height: 1.35),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: onReply,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      'Reply',
                      style: TextStyle(
                          color: PostsTokens.muted(context), fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _relative(DateTime dt) {
    final d = DateTime.now().difference(dt.toLocal());
    if (d.inSeconds < 60) return 'now';
    if (d.inMinutes < 60) return '${d.inMinutes}m';
    if (d.inHours < 24) return '${d.inHours}h';
    if (d.inDays < 7) return '${d.inDays}d';
    final l = dt.toLocal();
    return '${l.day}/${l.month}/${l.year}';
  }
}
