import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../models/post.dart';
import '../../services/connection_monitor.dart';
import '../../services/posts.dart';
import '../../ui/errors.dart';
import '../../ui/states.dart';
import '../../screens/chat/widgets/avatar.dart';
import '../posts_theme.dart';
import '../widgets/reactions/reaction_selector.dart';

typedef CommentSubmitWithClientId = Future<PostComment> Function({
  required String postId,
  required String content,
  String? parentId,
  String? clientId,
});

/// Comment thread for a post. Used as a bottom sheet on compact screens and
/// as an embedded side panel on desktop / post detail.
///
/// Features: keyset pagination, one-level threaded replies with reply context,
/// comment reactions, inline edit/delete with permissions, profile navigation,
/// keyboard-aware composer, optimistic submit with rollback and retry.
///
/// Presentational contract is injectable ([loadPage]/[submitComment]/etc.) so
/// tests can drive it without a network. [loadComments] is a legacy hook kept
/// for the existing widget tests.
class CommentsSheet extends StatefulWidget {
  const CommentsSheet({
    super.key,
    required this.postId,
    required this.initialCount,
    this.currentUserId,
    this.postOwnerId,
    this.onCommentCountChanged,
    this.onOpenProfile,
    this.embedded = false,
    this.fetchPost,
    this.loadComments,
    this.loadPage = PostsApi.fetchCommentsPage,
    this.submitComment,
    this.submitCommentWithClientId = PostsApi.addComment,
    this.editComment = PostsApi.editComment,
    this.deleteComment = PostsApi.deleteComment,
    this.reactComment = PostsApi.setCommentReaction,
  });

  final String postId;
  final int initialCount;
  final String? currentUserId;
  final String? postOwnerId;

  /// Called with the new total comment count after a successful add/delete.
  final ValueChanged<int>? onCommentCountChanged;
  final ValueChanged<String>? onOpenProfile;

  /// When true, renders without a modal bottom-sheet drag handle / close bar
  /// (for desktop and post-detail side panels).
  final bool embedded;

  /// Legacy injectable loader (returns the full list).
  /// Optional authoritative count refresh after deleting a comment and its
  /// replies. Tests and legacy hosts can omit it and use the local fallback.
  final Future<BroPost?> Function(String postId)? fetchPost;
  final Future<List<PostComment>> Function(String postId, {int limit})?
      loadComments;
  final Future<PostCommentsPage> Function(String postId,
      {int limit, DateTime? before, String? beforeId}) loadPage;
  /// Legacy injectable submit hook. New hosts should use
  /// [submitCommentWithClientId] so retries retain an idempotency key.
  final Future<PostComment> Function({
    required String postId,
    required String content,
    String? parentId,
  })? submitComment;
  final CommentSubmitWithClientId submitCommentWithClientId;
  final Future<PostComment> Function(String commentId, String content)
      editComment;
  final Future<void> Function(String commentId) deleteComment;
  final Future<String?> Function(String commentId, String? emoji) reactComment;

  @override
  State<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<CommentsSheet> {
  final TextEditingController _composer = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<PostComment> _comments = [];
  String? _replyingTo;
  String? _replyingToLabel;
  String? _editingId;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _submitting = false;
  Object? _error;
  /// Composer-only submit/edit error, kept separate from [ _error ] (list load
  /// errors) so a failed send doesn't replace the whole thread with an error.
  Object? _composeError;
  int _count = 0;
  String? _cursorId;
  DateTime? _cursorCreated;
  bool _disposed = false;
  int _generation = 0;
  int _submitOperation = 0;
  String? _pendingClientId;
  String? _pendingClientText;
  String? _pendingClientParent;
  final Set<String> _reactionPending = <String>{};

  static const int _pageSize = 30;

  @override
  void initState() {
    super.initState();
    _count = widget.initialCount;
    _scroll.addListener(_onScroll);
    _loadFirst();
  }

  @override
  void didUpdateWidget(covariant CommentsSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.postId != widget.postId) {
      _generation++;
      _submitOperation++;
      _submitting = false;
      _comments.clear();
      _replyingTo = null;
      _replyingToLabel = null;
      _editingId = null;
      _composer.clear();
      _resetPendingCommentOperation();
      _count = widget.initialCount;
      _loadFirst();
    } else if (oldWidget.initialCount != widget.initialCount && !_submitting) {
      _count = widget.initialCount;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _submitOperation++;
    _scroll.removeListener(_onScroll);
    _composer.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients || _loading || _loadingMore || !_hasMore) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 220) {
      unawaited(_loadMore());
    }
  }

  Future<void> _loadFirst() async {
    if (_disposed || !mounted) return;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _error = null;
      _hasMore = true;
    });
    try {
      final page = await _fetchPage();
      if (_disposed || !mounted || generation != _generation) return;
      setState(() {
        _comments
          ..clear()
          ..addAll(page.comments);
        _cursorCreated = null;
        _cursorId = null;
        _updateCursor(page.comments);
        _hasMore = page.hasMore && page.comments.isNotEmpty;
        _loading = false;
      });
    } catch (e) {
      if (_disposed || !mounted || generation != _generation) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<PostCommentsPage> _fetchPage({
    DateTime? before,
    String? beforeId,
  }) async {
    if (widget.loadComments != null) {
      final list = await widget.loadComments!(
        widget.postId,
        limit: before == null ? _pageSize : _comments.length + _pageSize,
      );
      return PostCommentsPage(comments: list, hasMore: false);
    }
    return widget.loadPage(
      widget.postId,
      limit: _pageSize,
      before: before,
      beforeId: beforeId,
    );
  }

  void _updateCursor(List<PostComment> comments) {
    if (comments.isEmpty) return;
    final last = comments.last;
    _cursorCreated = last.createdAt;
    _cursorId = last.id;
  }

  Future<void> _loadMore() async {
    if (_disposed || !mounted || _loadingMore || !_hasMore ||
        _cursorCreated == null || _cursorId == null) return;
    final generation = _generation;
    final before = _cursorCreated;
    final beforeId = _cursorId;
    setState(() => _loadingMore = true);
    try {
      final page = await _fetchPage(before: before, beforeId: beforeId);
      if (_disposed || !mounted || generation != _generation) return;
      var added = 0;
      setState(() {
        final seen = _comments.map((c) => c.id).toSet();
        for (final c in page.comments) {
          if (seen.add(c.id)) {
            _comments.add(c);
            added++;
          }
        }
        _updateCursor(page.comments);
        _hasMore = page.hasMore && page.comments.isNotEmpty && added > 0;
        _loadingMore = false;
      });
    } catch (e) {
      if (_disposed || !mounted || generation != _generation) return;
      setState(() => _loadingMore = false);
      _snack(friendlyErrorMessage(e, fallback: "Couldn't load more comments."));
    }
  }

  void _updateCount(int delta) {
    _count = (_count + delta).clamp(0, 1000000).toInt();
    widget.onCommentCountChanged?.call(_count);
  }

  void _resetPendingCommentOperation() {
    _pendingClientId = null;
    _pendingClientText = null;
    _pendingClientParent = null;
  }

  String _commentOperationId(String text, String? parent) {
    if (_pendingClientId == null ||
        _pendingClientText != text ||
        _pendingClientParent != parent) {
      _pendingClientId = const Uuid().v4();
      _pendingClientText = text;
      _pendingClientParent = parent;
    }
    return _pendingClientId!;
  }

  Future<void> _send() async {
    if (_submitting) return;
    final text = _composer.text.trim();
    if (text.isEmpty) return;
    if (text.length > 1000) {
      setState(() => _composeError = 'Comments are limited to 1000 characters.');
      return;
    }
    if (!ConnectionMonitor.isOnline.value) {
      _snack("You're offline — reconnect to post your comment.");
      return;
    }
    final operation = ++_submitOperation;
    final postId = widget.postId;
    setState(() {
      _submitting = true;
      _composeError = null;
    });
    final parent = _replyingTo;
    final editing = _editingId;
    if (editing != null) {
      try {
        final updated = await widget.editComment(editing, text);
        if (_disposed || !mounted || operation != _submitOperation ||
            widget.postId != postId) return;
        setState(() {
          final i = _comments.indexWhere((c) => c.id == editing);
          if (i >= 0) _comments[i] = updated;
          _editingId = null;
          _composer.clear();
          _resetPendingCommentOperation();
        });
      } catch (e) {
        if (!_disposed && mounted && operation == _submitOperation &&
            widget.postId == postId) {
          setState(() => _composeError = friendlyErrorMessage(e,
              fallback: "Couldn't edit your comment. Try again."));
        }
      } finally {
        if (mounted && operation == _submitOperation) {
          setState(() => _submitting = false);
        }
      }
      return;
    }

    // Keep the operation id for this exact text/parent until the request
    // succeeds. A retry then reuses the id instead of creating a new comment.
    final clientId = _commentOperationId(text, parent);
    // Optimistic: clear the composer and append the created comment on success.
    _composer.clear();
    setState(() => _replyingTo = null);
    _composeError = null;
    try {
      final legacySubmit = widget.submitComment;
      final created = legacySubmit == null
          ? await widget.submitCommentWithClientId(
              postId: postId,
              content: text,
              parentId: parent,
              clientId: clientId,
            )
          : await legacySubmit(
              postId: postId,
              content: text,
              parentId: parent,
            );
      if (!_disposed && mounted && operation == _submitOperation &&
          widget.postId == postId) {
        var added = false;
        setState(() {
          if (_comments.every((c) => c.id != created.id)) {
            _comments.add(created);
            added = true;
          }
        });
        if (added) {
          _updateCount(1);
          _scrollToBottom();
        }
        _resetPendingCommentOperation();
      }
    } catch (e) {
      if (!_disposed && mounted && operation == _submitOperation &&
          widget.postId == postId) {
        setState(() => _composeError = friendlyErrorMessage(e,
            fallback: "Couldn't post your comment. Try again."));
        // Restore the composer text AND the reply target so a retry re-sends
        // to the same parent instead of silently publishing a top-level reply.
        _composer.text = text;
        _replyingTo = parent;
      }
    } finally {
      if (mounted && operation == _submitOperation) {
        setState(() => _submitting = false);
      }
    }
  }

  void _startReply(PostComment comment) {
    _resetPendingCommentOperation();
    setState(() {
      _replyingTo = comment.id;
      _replyingToLabel = comment.authorLabel;
      _editingId = null;
    });
    FocusScope.of(context).requestFocus();
  }

  void _startEdit(PostComment comment) {
    _resetPendingCommentOperation();
    setState(() {
      _editingId = comment.id;
      _replyingTo = null;
      _replyingToLabel = null;
      _composer.text = comment.content;
    });
    FocusScope.of(context).requestFocus();
  }

  void _cancelComposeContext() {
    _resetPendingCommentOperation();
    setState(() {
      _replyingTo = null;
      _replyingToLabel = null;
      _editingId = null;
      _composer.clear();
    });
  }

  Future<void> _delete(PostComment comment) async {
    final generation = _generation;
    final postId = widget.postId;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete comment?'),
        content: const Text('This removes the comment and its replies.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !_isCurrent(generation, postId)) return;
    try {
      await widget.deleteComment(comment.id);
      if (!_isCurrent(generation, postId)) return;
      var removed = 0;
      setState(() {
        final before = _comments.length;
        _comments.removeWhere(
            (c) => c.id == comment.id || c.parentId == comment.id);
        removed = before - _comments.length;
      });
      if (removed > 0) _updateCount(-removed);
      final fetchPost = widget.fetchPost;
      if (fetchPost != null) {
        try {
          final post = await fetchPost(comment.postId);
          if (!_isCurrent(generation, postId)) return;
          if (post != null) {
            _count = post.commentCount.clamp(0, 1000000).toInt();
            widget.onCommentCountChanged?.call(_count);
          }
        } catch (_) {
          // The local decrement remains a safe fallback if the refresh fails.
        }
      }
      if (!_isCurrent(generation, postId)) return;
      _snack('Comment deleted');
    } catch (e) {
      if (!_isCurrent(generation, postId)) return;
      _snack(friendlyErrorMessage(e, fallback: "Couldn't delete comment."));
    }
  }

  Future<void> _react(PostComment comment, String? emoji) async {
    if (!ConnectionMonitor.isOnline.value) {
      _snack("You're offline — reconnect to react.");
      return;
    }
    if (_reactionPending.contains(comment.id)) return;
    final generation = _generation;
    final postId = widget.postId;
    _reactionPending.add(comment.id);
    final previous = comment.myReaction;
    final previousCount = comment.reactionCount;
    final nextCount = (previous == null ? 1 : 0) +
        previousCount -
        (emoji == null ? (previous != null ? 1 : 0) : 0);
    _replaceComment(comment.copyWith(
      myReaction: emoji,
      clearMyReaction: emoji == null,
      reactionCount: nextCount < 0 ? 0 : nextCount,
    ));
    try {
      final resolved = await widget.reactComment(comment.id, emoji);
      if (!_isCurrent(generation, postId)) return;
      final index = _comments.indexWhere((c) => c.id == comment.id);
      if (index < 0) return;
      final current = _comments[index];
      // Do not overwrite a newer edit or a newer reaction with this response.
      if (current.myReaction != emoji) return;
      final settledCount = resolved == null
          ? (previous == null ? previousCount : (previousCount > 0 ? previousCount - 1 : 0))
          : (nextCount < 0 ? 0 : nextCount);
      _replaceComment(current.copyWith(
        myReaction: resolved,
        clearMyReaction: resolved == null,
        reactionCount: settledCount,
      ));
    } catch (e) {
      if (!_isCurrent(generation, postId)) return;
      final index = _comments.indexWhere((c) => c.id == comment.id);
      if (index >= 0 && _comments[index].myReaction == emoji) {
        _replaceComment(_comments[index].copyWith(
          myReaction: previous,
          clearMyReaction: previous == null,
          reactionCount: previousCount,
        ));
      }
      _snack(friendlyErrorMessage(e, fallback: "Couldn't add reaction."));
    } finally {
      _reactionPending.remove(comment.id);
    }
  }

  Future<void> _pickReaction(PostComment comment) async {
    final generation = _generation;
    final postId = widget.postId;
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('React to comment'),
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: ReactionSelector(
              selected: comment.myReaction,
              compact: true,
              onSelected: (emoji) => Navigator.of(ctx).pop(emoji),
            ),
          ),
        ],
      ),
    );
    if (!_isCurrent(generation, postId)) return;
    if (picked != null) await _react(comment, picked);
  }

  bool _isCurrent(int generation, String postId) =>
      !_disposed && mounted && generation == _generation &&
      widget.postId == postId;

  void _replaceComment(PostComment updated) {
    setState(() {
      final i = _comments.indexWhere((c) => c.id == updated.id);
      if (i >= 0) _comments[i] = updated;
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  void _snack(String msg) {
    if (_disposed || !mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  /// Groups top-level comments with their direct replies (one level deep).
  /// Replies get their reply-context (`↳ parent`) derived from the parent so a
  /// reply that only carries `parentId` still renders its breadcrumb.
  List<_Thread> _threads() {
    final byId = {for (final c in _comments) c.id: c};
    final children = <String, List<PostComment>>{};
    final roots = <PostComment>[];
    for (final c in _comments) {
      final parentId = c.parentId;
      if (parentId != null && byId.containsKey(parentId)) {
        final parent = byId[parentId]!;
        final enriched = (c.replyToUsername != null || c.replyToContent != null)
            ? c
            : c.copyWith(
                replyToUserId: parent.userId,
                replyToUsername: parent.authorLabel,
                replyToContent: parent.content,
              );
        children.putIfAbsent(parentId, () => []).add(enriched);
      } else {
        roots.add(c);
      }
    }
    return [
      for (final root in roots)
        _Thread(root: root, replies: children[root.id] ?? const []),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: widget.embedded,
      bottom: widget.embedded,
      child: Column(
        mainAxisSize: widget.embedded ? MainAxisSize.max : MainAxisSize.min,
        children: [
          if (!widget.embedded)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Text(
                    '$_count comments',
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
          Expanded(
            child: _loading
                ? const Center(child: BroSpinner())
                : _error != null
                    ? AppErrorState(
                        title: "Comments didn't load",
                        detail: friendlyErrorMessage(_error,
                            fallback: 'Please try again.'),
                        onRetry: _loadFirst,
                      )
                    : _comments.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                'No comments yet. Start the conversation.',
                                style: TextStyle(
                                    color: PostsTokens.muted(context),
                                    fontSize: 13),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          )
                        : _CommentList(
                            threads: _threads(),
                            controller: _scroll,
                            hasMore: _hasMore,
                            loadingMore: _loadingMore,
                            onLoadMore: _loadMore,
                            currentUserId: widget.currentUserId,
                            postOwnerId: widget.postOwnerId,
                            onOpenProfile: widget.onOpenProfile,
                            onReply: _startReply,
                            onEdit: _startEdit,
                            onDelete: _delete,
                            onReact: _react,
                            onPickReaction: _pickReaction,
                          ),
          ),
          _buildComposer(scheme),
        ],
      ),
    );
  }

  Widget _buildComposer(ColorScheme scheme) {
    final replying = _replyingTo != null;
    final editing = _editingId != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (replying || editing)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Icon(editing ? Icons.edit_outlined : Icons.reply, size: 15),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      editing
                          ? 'Editing comment'
                          : 'Replying to ${_replyingToLabel ?? 'a comment'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: PostsTokens.muted(context), fontSize: 12),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cancel',
                    visualDensity: VisualDensity.compact,
                    onPressed: _cancelComposeContext,
                    icon: const Icon(Icons.close, size: 16),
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
                  maxLength: 1000,
                  decoration: InputDecoration(
                    hintText: editing
                        ? 'Edit your comment…'
                        : replying
                            ? 'Write a reply…'
                            : 'Add a comment…',
                    isDense: true,
                    filled: true,
                    fillColor: scheme.surfaceContainerHighest
                        .withValues(alpha: 0.5),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    counterText: '',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: editing ? 'Save edit' : 'Post comment',
                onPressed: _submitting ? null : _send,
                icon: _submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(editing ? Icons.check : Icons.send),
              ),
            ],
          ),
          if (_composeError != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    friendlyErrorMessage(_composeError, fallback: 'Try again.'),
                    style: TextStyle(color: scheme.error, fontSize: 12),
                  ),
                ),
                TextButton(onPressed: _send, child: const Text('Retry')),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _CommentList extends StatelessWidget {
  const _CommentList({
    required this.threads,
    required this.controller,
    required this.hasMore,
    required this.loadingMore,
    required this.onLoadMore,
    required this.currentUserId,
    required this.postOwnerId,
    required this.onOpenProfile,
    required this.onReply,
    required this.onEdit,
    required this.onDelete,
    required this.onReact,
    required this.onPickReaction,
  });

  final List<_Thread> threads;
  final ScrollController controller;
  final bool hasMore;
  final bool loadingMore;
  final VoidCallback onLoadMore;
  final String? currentUserId;
  final String? postOwnerId;
  final ValueChanged<String>? onOpenProfile;
  final void Function(PostComment) onReply;
  final void Function(PostComment) onEdit;
  final void Function(PostComment) onDelete;
  final void Function(PostComment, String?) onReact;
  final void Function(PostComment) onPickReaction;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      controller: controller,
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: threads.length + (hasMore ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == threads.length) {
          return loadingMore
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: BroSpinner()),
                )
              : Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Center(
                    child: TextButton(
                      onPressed: onLoadMore,
                      child: const Text('Load more comments'),
                    ),
                  ),
                );
        }
        final thread = threads[i];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CommentTile(
              comment: thread.root,
              isMine: currentUserId != null && thread.root.userId == currentUserId,
              canDelete: currentUserId != null &&
                  (thread.root.userId == currentUserId ||
                      thread.root.userId == postOwnerId),
              onReply: () => onReply(thread.root),
              onEdit: () => onEdit(thread.root),
              onDelete: () => onDelete(thread.root),
              onReact: (e) => onReact(thread.root, e),
              onPickReaction: () => onPickReaction(thread.root),
              onOpenProfile: onOpenProfile,
            ),
            for (final reply in thread.replies)
              Padding(
                padding: const EdgeInsets.only(left: 42),
                child: _CommentTile(
                  comment: reply,
                  isReply: true,
                  isMine: currentUserId != null && reply.userId == currentUserId,
                  canDelete: currentUserId != null &&
                      (reply.userId == currentUserId ||
                          reply.userId == postOwnerId),
                  onReply: () => onReply(reply),
                  onEdit: () => onEdit(reply),
                  onDelete: () => onDelete(reply),
                  onReact: (e) => onReact(reply, e),
                  onPickReaction: () => onPickReaction(reply),
                  onOpenProfile: onOpenProfile,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Thread {
  const _Thread({required this.root, required this.replies});
  final PostComment root;
  final List<PostComment> replies;
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({
    required this.comment,
    required this.isMine,
    required this.canDelete,
    required this.onReply,
    required this.onEdit,
    required this.onDelete,
    required this.onReact,
    required this.onPickReaction,
    required this.onOpenProfile,
    this.isReply = false,
  });

  final PostComment comment;
  final bool isMine;
  final bool canDelete;
  final bool isReply;
  final VoidCallback onReply;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<String?> onReact;
  final VoidCallback onPickReaction;
  final ValueChanged<String>? onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final avatarUrl = comment.avatarUrl;
    final muted = PostsTokens.muted(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => onOpenProfile?.call(comment.userId),
            child: Avatar(
              name: comment.authorLabel,
              url: avatarUrl,
              digitalConfig: comment.avatarConfig,
              size: isReply ? 28.0 : 36.0,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    GestureDetector(
                      onTap: () => onOpenProfile?.call(comment.userId),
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
                      style: TextStyle(color: muted, fontSize: 11),
                    ),
                    if (comment.isEdited) ...[
                      const SizedBox(width: 4),
                      Text('· edited', style: TextStyle(color: muted, fontSize: 10)),
                    ],
                  ],
                ),
                if (comment.replyToUsername != null ||
                    comment.replyToContent != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '↳ ${comment.replyToUsername ?? 'comment'}: ${comment.replyToContent ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: muted, fontSize: 11),
                    ),
                  ),
                const SizedBox(height: 2),
                Text(
                  comment.content,
                  style: TextStyle(
                    color: isMine
                        ? Theme.of(context).colorScheme.onSurface
                        : PostsTokens.text(context),
                    fontSize: 13.5,
                    height: 1.35,
                  ),
                ),
                Row(
                  children: [
                    TextButton(
                      onPressed: onReply,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text('Reply',
                          style: TextStyle(color: muted, fontSize: 12)),
                    ),
                    InkWell(
                      onLongPress: onPickReaction,
                      onTap: () => onReact(
                        comment.myReaction == '❤️' ? null : '❤️',
                      ),
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (comment.myReaction != null)
                              Text(comment.myReaction!, style: const TextStyle(fontSize: 13)),
                            const SizedBox(width: 2),
                            Text(
                              comment.reactionCount > 0
                                  ? '${comment.reactionCount}'
                                  : 'React',
                              style: TextStyle(
                                  color: comment.myReaction != null
                                      ? PostsTokens.accent(context)
                                      : muted,
                                  fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (isMine)
                      TextButton(
                        onPressed: onEdit,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text('Edit',
                            style: TextStyle(color: muted, fontSize: 12)),
                      ),
                    if (canDelete)
                      TextButton(
                        onPressed: onDelete,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text('Delete',
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                                fontSize: 12)),
                      ),
                  ],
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
