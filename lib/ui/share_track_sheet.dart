import 'dart:async';

import 'package:flutter/material.dart';

import '../models/music_track.dart';
import '../models/profile.dart';
import '../services/core/supabase.dart';
import '../theme/app_colors.dart';

Future<bool?> showShareTrackSheet(
  BuildContext context,
  MusicTrack track,
) =>
    showModalBottomSheet<bool>(
      context: context,
      backgroundColor: P.surface,
      isScrollControlled: true,
      builder: (_) => ShareTrackSheet(track: track),
    );

/// Picks a conversation and sends the track through the normal encrypted
/// message path. No provider media is uploaded or proxied.
class ShareTrackSheet extends StatefulWidget {
  const ShareTrackSheet({super.key, required this.track});

  final MusicTrack track;

  @override
  State<ShareTrackSheet> createState() => _ShareTrackSheetState();
}

class _ShareTrackSheetState extends State<ShareTrackSheet> {
  List<Conversation> _conversations = const <Conversation>[];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final rows = await Supa.fetchConversations();
      if (!mounted) return;
      setState(() {
        _conversations = rows;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load conversations';
        _loading = false;
      });
    }
  }

  String get _shareText {
    final line = 'Now listening to ${widget.track.title} by '
        '${widget.track.artistName}';
    final url = widget.track.canonicalUrl;
    return url.isEmpty ? line : '$line\n$url';
  }

  Future<void> _share(Conversation conversation) async {
    try {
      await Supa.sendMessageWithReply(
        conversationId: conversation.id,
        content: _shareText,
      );
      unawaited(() async {
        try {
          await Supa.recordMusicShare(widget.track);
        } catch (_) {
          // Sharing succeeded; the analytics event must not block the UI.
        }
      }());
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not share to chat')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Send to Chat',
                      style: TextStyle(
                        color: P.text,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: P.muted),
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                ],
             ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                _shareText,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: P.muted, fontSize: 12),
              ),
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(color: P.primary),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Text(_error!, style: const TextStyle(color: P.text)),
              )
            else if (_conversations.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'No conversations yet',
                  style: TextStyle(color: P.text),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  itemCount: _conversations.length,
                  separatorBuilder: (_, __) => Divider(
                    height: 1,
                    color: P.border.withValues(alpha: 0.5),
                  ),
                  itemBuilder: (context, index) {
                    final conversation = _conversations[index];
                    final name = conversation.peerDisplayName?.isNotEmpty == true
                        ? conversation.peerDisplayName!
                        : conversation.peerUsername?.isNotEmpty == true
                            ? conversation.peerUsername!
                            : 'Conversation';
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: P.surfaceHigh,
                        child: Text(
                          name.substring(0, 1).toUpperCase(),
                          style: const TextStyle(color: P.text),
                        ),
                      ),
                      title: Text(
                        name,
                        style: const TextStyle(color: P.text),
                      ),
                      subtitle: const Text(
                        'Send this track',
                        style: TextStyle(color: P.muted, fontSize: 11),
                      ),
                      onTap: () => unawaited(_share(conversation)),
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
