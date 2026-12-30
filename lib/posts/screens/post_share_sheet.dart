import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/post.dart';
import '../../models/profile.dart';
import '../../screens/chat/widgets/avatar.dart';
import '../../services/connection_monitor.dart';
import '../../services/posts.dart';
import '../../services/supabase.dart';
import '../../ui/errors.dart';
import '../../ui/states.dart';
import '../posts_theme.dart';

/// Share a post to Bro conversations, copy its stable link, or open the
/// platform share sheet. Every action performs a real operation.
class PostShareSheet extends StatefulWidget {
  const PostShareSheet({super.key, required this.post});

  final BroPost post;

  static Future<void> show(BuildContext context, BroPost post) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => PostShareSheet(post: post),
      );

  @override
  State<PostShareSheet> createState() => _PostShareSheetState();
}

class _PostShareSheetState extends State<PostShareSheet> {
  late Future<List<Conversation>> _conversationsFuture;
  final TextEditingController _search = TextEditingController();
  String? _sendingId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _conversationsFuture = Supa.fetchConversations();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String get _link => PostsApi.shareLink(widget.post.id);

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _copyLink() async {
    await Clipboard.setData(ClipboardData(text: _link));
    if (!mounted) return;
    _snack('Post link copied');
    Navigator.of(context).pop();
  }

  Future<void> _nativeShare() async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: '${widget.post.author.label} shared a post on BRO\n$_link',
          subject: 'BRO Post',
        ),
      );
    } catch (e) {
      if (mounted) {
        _snack(friendlyErrorMessage(e,
            fallback: "Couldn't share this post."));
      }
    }
  }

  Future<void> _sendToConversation(String conversationId, String label) async {
    if (_sendingId != null) return;
    if (!ConnectionMonitor.isOnline.value) {
      _snack("You're offline — connect to share this post.");
      return;
    }
    setState(() {
      _sendingId = conversationId;
      _error = null;
    });
    try {
      await Supa.sendMessage(
        conversationId,
        'Shared a post by ${widget.post.author.label}: $_link',
      );
      if (!mounted) return;
      _snack('Sent to $label');
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorMessage(e, fallback: "Couldn't send this post.");
        _sendingId = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.72,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(
                children: [
                  Text(
                    'Share post',
                    style: TextStyle(
                      color: PostsTokens.text(context),
                      fontSize: 18,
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
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: _QuickAction(
                      icon: Icons.link,
                      label: 'Copy link',
                      onTap: _copyLink,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _QuickAction(
                      icon: Icons.ios_share,
                      label: 'More',
                      onTap: _nativeShare,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search conversations',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  isDense: true,
                  filled: true,
                  fillColor: Theme.of(context)
                      .colorScheme
                      .surfaceContainerHighest
                      .withValues(alpha: 0.5),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  _error!,
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.error, fontSize: 12),
                ),
              ),
            const Divider(height: 1),
            Expanded(
              child: FutureBuilder<List<Conversation>>(
                future: _conversationsFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: BroSpinner());
                  }
                  if (snapshot.hasError) {
                    return AppErrorState(
                      title: "Conversations didn't load",
                      detail: friendlyErrorMessage(snapshot.error),
                      onRetry: () => setState(() =>
                          _conversationsFuture = Supa.fetchConversations()),
                    );
                  }
                  final query = _search.text.trim().toLowerCase();
                  final conversations = (snapshot.data ?? const <dynamic>[])
                      .where((c) {
                    if (query.isEmpty) return true;
                    return c.peerLabel.toLowerCase().contains(query);
                  }).toList();
                  if (conversations.isEmpty) {
                    return Center(
                      child: Text(
                        query.isEmpty
                            ? 'No conversations yet'
                            : 'No matching conversations',
                        style: TextStyle(
                            color: PostsTokens.muted(context), fontSize: 13),
                      ),
                    );
                  }
                  return ListView.builder(
                    itemCount: conversations.length,
                    itemBuilder: (context, i) {
                      final conv = conversations[i];
                      final id = conv.id;
                      final label = conv.peerLabel;
                      final busy = _sendingId == id;
                      return ListTile(
                        leading: Avatar(
                          name: label,
                          size: 42,
                          url: conv.peerAvatarUrl,
                          digitalConfig: conv.peerAvatarConfig,
                        ),
                        title: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.send_outlined, size: 18),
                        onTap: _sendingId != null
                            ? null
                            : () => _sendToConversation(id, label),
                      );
                    },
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

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: Theme.of(context)
              .colorScheme
              .surfaceContainerHighest
              .withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: PostsTokens.hairline(context)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: PostsTokens.accent(context)),
            const SizedBox(height: 4),
            Text(label,
                style: TextStyle(
                    color: PostsTokens.text(context),
                    fontSize: 12,
                    fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

