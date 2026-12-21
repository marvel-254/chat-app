import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../models/post.dart';
import '../../../services/posts.dart';
import '../../../ui/errors.dart';
import '../../../ui/states.dart';
import '../../../widgets/cached_image.dart';
import '../../posts_theme.dart';
import 'emoji_reactions.dart';

/// Bottom sheet that lists every reaction on a post, grouped by emoji with
/// avatars and names, newest first.
class ReactionSummarySheet extends StatefulWidget {
  const ReactionSummarySheet({
    super.key,
    required this.postId,
    this.loadReactions = PostsApi.reactionsFor,
  });

  final String postId;
  final Future<List<PostReactionEntry>> Function(String postId) loadReactions;

  @override
  State<ReactionSummarySheet> createState() => _ReactionSummarySheetState();
}

class _ReactionSummarySheetState extends State<ReactionSummarySheet> {
  late Future<List<PostReactionEntry>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.loadReactions(widget.postId);
  }

  void _retry() {
    setState(() {
      _future = widget.loadReactions(widget.postId);
    });
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: PostsTokens.hairline(context),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Reactions',
              style: TextStyle(
                color: PostsTokens.text(context),
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                for (final emoji in kPostReactionEmojis)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ReactionEmoji(emoji: emoji, size: 18),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Flexible(
              child: FutureBuilder<List<PostReactionEntry>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const SizedBox(
                      height: 120,
                      child: Center(child: BroSpinner(size: 24)),
                    );
                  }
                  if (snapshot.hasError) {
                    return SizedBox(
                      height: 160,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              friendlyErrorMessage(snapshot.error,
                                  fallback: "Reactions didn't load."),
                              style: const TextStyle(fontSize: 13),
                            ),
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed: _retry,
                              icon: const Icon(Icons.refresh),
                              label: const Text('Try again'),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  final reactions = snapshot.data ?? const <PostReactionEntry>[];
                  if (reactions.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 32),
                      child: Text(
                        'No reactions yet. Be the first!',
                        style: TextStyle(color: PostsTokens.muted(context)),
                      ),
                    );
                  }
                  return SizedBox(
                    height: math.min(reactions.length * 56.0 + 16, 360),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: reactions.length,
                      itemBuilder: (context, i) =>
                          _ReactionRow(entry: reactions[i]),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReactionRow extends StatelessWidget {
  const _ReactionRow({required this.entry});

  final PostReactionEntry entry;

  @override
  Widget build(BuildContext context) {
    final avatar = entry.avatarUrl;
    final label = entry.displayName?.trim().isNotEmpty == true
        ? entry.displayName!
        : (entry.username?.isNotEmpty == true ? entry.username! : 'Bro');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          if (avatar != null && avatar.isNotEmpty)
            CachedImage(
              url: avatar,
              width: 40,
              height: 40,
              fit: BoxFit.cover,
              semanticLabel: '$label profile photo',
            )
          else
            CircleAvatar(
              radius: 20,
              backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Text(
                label.isNotEmpty ? label[0].toUpperCase() : '?',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '@$label',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: PostsTokens.text(context),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ReactionEmoji(emoji: entry.emoji, size: 22),
        ],
      ),
    );
  }
}
