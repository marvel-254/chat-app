import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/post.dart';
import '../../routes/posts_routes.dart';
import '../../services/connection_monitor.dart';
import '../../services/posts.dart';
import '../../services/supabase.dart';
import '../../ui/errors.dart';
import '../posts_theme.dart';
import '../screens/post_share_sheet.dart';
import 'reactions/reaction_summary_sheet.dart';

/// Real post actions shared by the feed, detail, profile grid and saved posts.
///
/// Every tile performs an actual Supabase / platform operation. Ownership and
/// audience are additionally enforced by RLS on the server.
abstract final class PostActionMenu {
  static Future<void> show(
    BuildContext context, {
    required BroPost post,
    String? currentUserId,
    bool isSaved = false,
    ValueChanged<bool>? onSaveChanged,
    VoidCallback? onChanged,
    VoidCallback? onDeleted,
    VoidCallback? onHidden,
  }) {
    final isOwner = currentUserId != null && currentUserId == post.userId;
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text(
                isOwner ? 'Your post' : 'Post options',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: PostsTokens.text(sheetContext),
                ),
              ),
            ),
            if (isOwner) ...[
              _Tile(
                icon: Icons.edit_outlined,
                label: 'Edit post',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  context.push(PostsRoutePaths.editPost(post.id), extra: post);
                },
              ),
              _Tile(
                icon: Icons.delete_outline,
                label: 'Delete post',
                destructive: true,
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  final ok = await _confirm(
                    context,
                    title: 'Delete this post?',
                    message:
                        'This permanently removes the post and its photos. This cannot be undone.',
                    confirmLabel: 'Delete',
                  );
                  if (ok != true || !context.mounted) return;
                  try {
                    await PostsApi.deletePost(post);
                    if (!context.mounted) return;
                    onDeleted?.call();
                    if (!context.mounted) return;
                    _toast(context, 'Post deleted');
                  } catch (e) {
                    if (!context.mounted) return;
                    _toast(
                        context,
                        friendlyErrorMessage(e,
                            fallback: "Couldn't delete this post."));
                  }
                },
              ),
              const Divider(height: 1),
            ],
            _Tile(
              icon: isSaved ? Icons.bookmark : Icons.bookmark_border_outlined,
              label: isSaved ? 'Remove from saved' : 'Save post',
              onTap: () async {
                Navigator.of(sheetContext).pop();
                if (!ConnectionMonitor.isOnline.value) {
                  _toast(context, "You're offline — reconnect to save posts.");
                  return;
                }
                final next = !isSaved;
                onSaveChanged?.call(next);
                try {
                  await PostsApi.toggleSave(post.id, next);
                  if (!context.mounted) return;
                  onChanged?.call();
                  if (!context.mounted) return;
                  _toast(context, next ? 'Saved' : 'Removed from saved');
                } catch (e) {
                  if (!context.mounted) return;
                  onSaveChanged?.call(isSaved);
                  _toast(context,
                      friendlyErrorMessage(e, fallback: "Couldn't update save."));
                }
              },
            ),
            _Tile(
              icon: Icons.send_outlined,
              label: 'Share to a chat',
              onTap: () {
                Navigator.of(sheetContext).pop();
                PostShareSheet.show(context, post);
              },
            ),
            _Tile(
              icon: Icons.content_copy_outlined,
              label: 'Copy post link',
              onTap: () async {
                Navigator.of(sheetContext).pop();
                await Clipboard.setData(
                    ClipboardData(text: PostsApi.shareLink(post.id)));
                if (!context.mounted) return;
                _toast(context, 'Post link copied');
              },
            ),
            _Tile(
              icon: Icons.ios_share,
              label: 'Share externally',
              onTap: () async {
                Navigator.of(sheetContext).pop();
                try {
                  await SharePlus.instance.share(
                    ShareParams(
                      text:
                          '${post.author.label} shared a post on BRO\n${PostsApi.shareLink(post.id)}',
                      subject: 'BRO Post',
                    ),
                  );
                } catch (e) {
                  if (!context.mounted) return;
                  _toast(context,
                      friendlyErrorMessage(e, fallback: "Couldn't share."));
                }
              },
            ),
            if (post.reactionCount > 0)
              _Tile(
                icon: Icons.emoji_emotions_outlined,
                label: 'See reactions (${post.reactionCount})',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  showModalBottomSheet<void>(
                    context: context,
                    showDragHandle: true,
                    builder: (_) => ReactionSummarySheet(postId: post.id),
                  );
                },
              ),
            const Divider(height: 1),
            if (!isOwner) ...[
              _Tile(
                icon: Icons.visibility_off_outlined,
                label: 'Hide this post',
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  try {
                    await PostsApi.hidePost(post.id);
                    if (!context.mounted) return;
                    onHidden?.call();
                    if (!context.mounted) return;
                    _toast(context, 'Post hidden');
                  } catch (e) {
                    if (!context.mounted) return;
                    _toast(context,
                        friendlyErrorMessage(e, fallback: "Couldn't hide post."));
                  }
                },
              ),
              _Tile(
                icon: Icons.flag_outlined,
                label: 'Report post',
                destructive: true,
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await _report(context, post, onHidden);
                },
              ),
              _Tile(
                icon: Icons.block,
                label: 'Block ${post.author.label}',
                destructive: true,
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  final ok = await _confirm(
                    context,
                    title: 'Block ${post.author.label}?',
                    message:
                        'You will no longer see their posts, and they will not be able to see yours.',
                    confirmLabel: 'Block',
                  );
                  if (ok != true || !context.mounted) return;
                  try {
                    await Supa.blockUser(post.userId);
                    await PostsApi.hidePost(post.id);
                    if (!context.mounted) return;
                    onHidden?.call();
                    if (!context.mounted) return;
                    _toast(context, 'User blocked');
                  } catch (e) {
                    if (!context.mounted) return;
                    _toast(context,
                        friendlyErrorMessage(e, fallback: "Couldn't block user."));
                  }
                },
              ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  static Future<void> _report(
    BuildContext context,
    BroPost post,
    VoidCallback? onHidden,
  ) async {
    if (!ConnectionMonitor.isOnline.value) {
      _toast(context, "You're offline — try again when connected.");
      return;
    }
    const reasons = [
      'Spam or scam',
      'Harassment or hate',
      'Explicit content',
      'Misinformation',
      'Other',
    ];
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Report this post'),
        children: [
          for (final reason in reasons)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(reason),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(reason),
              ),
            ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    try {
      await PostsApi.reportPost(
        postId: post.id,
        reportedUserId: post.userId,
        reason: choice,
      );
      await PostsApi.hidePost(post.id);
      if (!context.mounted) return;
      onHidden?.call();
      if (!context.mounted) return;
      _toast(context, 'Report submitted. Thanks for keeping BRO safe.');
    } catch (e) {
      if (!context.mounted) return;
      _toast(context,
          friendlyErrorMessage(e, fallback: "Couldn't submit your report."));
    }
  }

  static Future<bool?> _confirm(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
  }) =>
      showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(confirmLabel),
            ),
          ],
        ),
      );

  static void _toast(BuildContext context, String message) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final color = destructive
        ? Theme.of(context).colorScheme.error
        : PostsTokens.text(context);
    return ListTile(
      leading: Icon(icon, size: 21, color: color),
      title: Text(label, style: TextStyle(color: color, fontSize: 14)),
      onTap: onTap,
    );
  }
}
