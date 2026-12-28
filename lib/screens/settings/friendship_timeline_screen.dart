import 'package:flutter/material.dart';

import 'package:image_picker/image_picker.dart';

import '../../models/friendship_timeline.dart';
import '../../models/profile.dart';
import '../../services/friendship_timeline.dart';
import '../../services/supabase.dart';
import '../../ui/errors.dart';
import '../../ui/motion.dart';
import '../../ui/states.dart';
import '../chat/widgets/avatar.dart';
import '../../widgets/responsive_app_shell.dart';
import '../../widgets/cached_image.dart';

/// A private timeline between two friends: shared photos, important dates,
/// the first message, and pinned moments.
class FriendshipTimelineScreen extends StatefulWidget {
  const FriendshipTimelineScreen({
    super.key,
    required this.peerId,
    this.peer,
  });

  final String peerId;
  final Profile? peer;

  @override
  State<FriendshipTimelineScreen> createState() =>
      _FriendshipTimelineScreenState();
}

class _FriendshipTimelineScreenState extends State<FriendshipTimelineScreen> {
  late Future<List<FriendshipTimelineEntry>> _entries;
  Profile? _peer;
  final _dateTitle = TextEditingController();
  bool _remindAnnually = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _peer = widget.peer;
    _entries = FriendshipTimelineService.load(widget.peerId);
    if (widget.peer == null) {
      Supa.getProfile(widget.peerId).then((profile) {
        if (mounted && profile != null) setState(() => _peer = profile);
      });
    }
  }

  @override
  void dispose() {
    _dateTitle.dispose();
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    setState(() => _entries = FriendshipTimelineService.load(widget.peerId));
  }

  Future<void> _pickPhoto() async {
    if (_busy) return;
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 2400,
        maxHeight: 2400,
      );
      if (file == null) return;
      final caption = await _askCaption();
      if (caption == null) return;
      setState(() {
        _busy = true;
        _error = null;
      });
      await FriendshipTimelineService.addPhoto(
        widget.peerId,
        bytes: await file.readAsBytes(),
        filename: file.name,
        caption: caption,
      );
      _reload();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = friendlyErrorMessage(e,
          fallback: "We couldn't add that photo. Try another one."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Returns the caption (empty when skipped), or null when the user
  /// dismissed the dialog without choosing.
  Future<String?> _askCaption() async {
    var caption = '';
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: Text('Add a caption',
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface, fontSize: 17)),
        content: TextField(
          autofocus: true,
          maxLength: 140,
          onChanged: (value) => caption = value,
          style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
          decoration: const InputDecoration(
            hintText: 'Optional — a memory goes here',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, ''),
            child: const Text('Skip'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.primary,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
            ),
            onPressed: () => Navigator.pop(dialogContext, caption.trim()),
            child: const Text('Add photo'),
          ),
        ],
      ),
    );
  }

  Future<void> _addDate() async {
    if (_busy) return;
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: Theme.of(context).colorScheme.copyWith(
                primary: Theme.of(context).colorScheme.primary,
                onPrimary: Theme.of(context).colorScheme.onPrimary,
                surface: Theme.of(context).colorScheme.surface,
              ),
        ),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    final title = await _askDateTitle(picked);
    if (title == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await FriendshipTimelineService.addDate(
        widget.peerId,
        title: title,
        occursOn: picked,
        remindAnnually: _remindAnnually,
      );
      _reload();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = friendlyErrorMessage(e,
          fallback: "We couldn't save that date. Try again."));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askDateTitle(DateTime picked) {
    _dateTitle.clear();
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          backgroundColor: Theme.of(context).colorScheme.surface,
          title: Text('Important date',
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontSize: 17)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _dateTitle,
                autofocus: true,
                maxLength: 120,
                style:
                    TextStyle(color: Theme.of(context).colorScheme.onSurface),
                decoration: const InputDecoration(
                  hintText: 'Birthday, anniversary, the day we met…',
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Remember every year',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 14)),
                value: _remindAnnually,
                activeThumbColor: Theme.of(context).colorScheme.primary,
                onChanged: (value) =>
                    setDialogState(() => _remindAnnually = value),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
              ),
              onPressed: () {
                final value = _dateTitle.text.trim();
                Navigator.pop(dialogContext, value.isEmpty ? null : value);
              },
              child: const Text('Save date'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmRemove(FriendshipTimelineEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: Text('Remove from timeline?',
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface, fontSize: 17)),
        content: Text(
          entry.isPhoto
              ? 'This photo disappears for both of you.'
              : 'This date disappears for both of you.',
          style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 14,
              height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.primary),
            child: const Text('Remove for both'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      if (entry.isPhoto) {
        await FriendshipTimelineService.removePhoto(FriendshipPhoto(
          id: entry.id,
          conversationId: entry.conversationId,
          objectPath: entry.photoPath ?? '',
          createdAt: entry.createdAt,
        ));
      } else if (entry.isDate) {
        // Use the new deleteDate RPC that allows either friend to delete
        await FriendshipTimelineService.deleteDate(entry.id);
      }
      _reload();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = friendlyErrorMessage(e,
          fallback: "That didn't come off. Try again."));
    }
  }

  @override
  Widget build(BuildContext context) {
    final peer = _peer;
    return ResponsiveAppShell(
      title: 'Friendship timeline',
      subtitle: peer == null ? 'Your story together' : 'With ${peer.label}',
      navIndex: 0, // Settings is no longer a primary nav destination
      showBottomNavigation: false,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      actions: [
        IconButton(
          tooltip: 'Add important date',
          onPressed: _busy ? null : _addDate,
          icon: Icon(Icons.event_outlined,
              color: Theme.of(context).colorScheme.primary),
        ),
        IconButton(
          tooltip: 'Add photo',
          onPressed: _busy ? null : _pickPhoto,
          icon: _busy
              ? const BroSpinner(size: 18)
              : Icon(Icons.add_photo_alternate_outlined,
                  color: Theme.of(context).colorScheme.primary),
        ),
      ],
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(
                  children: [
                    Avatar(
                      name: peer?.peerInitial ?? '?',
                      url: peer?.avatarUrl,
                      digitalConfig: peer?.avatarConfig,
                      size: 40,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        peer == null
                            ? 'Shared moments, dates, and the first message.'
                            : 'Photos, dates, and moments you and ${peer.label} keep together.',
                        style: TextStyle(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 13,
                            height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: SoftErrorBanner(message: _error!),
                ),
              Expanded(
                child: FutureBuilder<List<FriendshipTimelineEntry>>(
                  future: _entries,
                  builder: (context, snapshot) {
                    return SkeletonHandoff(
                      loading: snapshot.connectionState == ConnectionState.waiting,
                      skeleton: const ListSkeleton(label: 'Loading your timeline'),
                      child: Builder(
                        builder: (context) {
                    if (snapshot.hasError) {
                      return AppErrorState(
                        title: "Your timeline didn't load",
                        detail: friendlyErrorMessage(snapshot.error,
                            fallback:
                                'Give it another try — it usually comes right back.'),
                        onRetry: _reload,
                      );
                    }
                    final entries = snapshot.data ?? const [];
                    if (entries.isEmpty) {
                      return AppEmptyState(
                        icon: Icons.auto_awesome_outlined,
                        title: 'No memories yet',
                        subtitle:
                            'Add the first photo or an important date, then pin a message in your chat to keep it here.',
                        action: FilledButton.tonalIcon(
                          onPressed: _pickPhoto,
                          style: FilledButton.styleFrom(
                            backgroundColor:
                                Theme.of(context).colorScheme.surface,
                            foregroundColor:
                                Theme.of(context).colorScheme.primary,
                          ),
                          icon: const Icon(Icons.add_photo_alternate_outlined,
                              size: 18),
                          label: const Text('Add a photo'),
                        ),
                      );
                    }
                    return RefreshIndicator(
                      color: Theme.of(context).colorScheme.primary,
                      backgroundColor: Theme.of(context).colorScheme.surface,
                      onRefresh: () async {
                        _reload();
                        await Future<void>.delayed(
                            const Duration(milliseconds: 400));
                      },
                      child: ListView.builder(
                        physics: elasticScrollPhysics(context),
                        padding: const EdgeInsets.fromLTRB(8, 12, 8, 24),
                        itemCount: entries.length,
                        itemBuilder: (context, index) => FadeSlideIn(
                          index: index.clamp(0, 8),
                          child: _TimelineTile(
                            entry: entries[index],
                            myId: Supa.currentUser?.id ?? '',
                            onRemove: () => _confirmRemove(entries[index]),
                          ),
                        ),
                      ),
                    );
                    },
                  ),
                );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TimelineTile extends StatelessWidget {
  const _TimelineTile({
    required this.entry,
    required this.myId,
    required this.onRemove,
  });

  final FriendshipTimelineEntry entry;
  final String myId;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: Theme.of(context)
                  .colorScheme
                  .outline
                  .withValues(alpha: 0.28)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _TimelineRail(entry: entry),
              const SizedBox(width: 14),
              Expanded(child: _content(context)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    if (entry.isPhoto) {
      return _PhotoContent(entry: entry, onRemove: onRemove);
    }
    final title = entry.isDate
        ? (entry.dateTitle ?? 'Important date')
        : (entry.momentPreview ?? '');
    final subtitle = entry.isDate
        ? 'Added ${_formatDate(entry.createdAt)}'
        : entry.isFirstMessage
            ? 'Where it all started · ${_formatDate(entry.createdAt)}'
            : 'Pinned · ${_formatDate(entry.momentPinnedAt ?? entry.createdAt)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title.trim().isEmpty ? 'Memory' : title.trim(),
          style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 15,
              fontWeight: FontWeight.w600,
              height: 1.35),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12.5),
        ),
        if (entry.momentSenderId != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              entry.momentSenderId == myId ? 'From you' : 'From your friend',
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 11.5,
                  fontStyle: FontStyle.italic),
            ),
          ),
        // Owner badge for dates/photos: shows who added this entry
        if (entry.ownerId != null && entry.ownerId!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: _OwnerBadge(
              ownerId: entry.ownerId!,
              myId: myId,
            ),
          ),
      ],
    );
  }

  static String _formatDate(DateTime value) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[value.month - 1]} ${value.day}, ${value.year}';
  }
}

class _TimelineRail extends StatelessWidget {
  const _TimelineRail({required this.entry});

  final FriendshipTimelineEntry entry;

  @override
  Widget build(BuildContext context) {
    final (icon, dayLabel) = switch (entry.kind) {
      FriendshipTimelineEntry.kindPhoto => (
          Icons.photo_outlined,
          _monthDay(entry.createdAt)
        ),
      FriendshipTimelineEntry.kindDate => (
          Icons.event_outlined,
          entry.occursOn == null
              ? 'Date'
              : _FriendshipDateLabel.dayLabel(entry.occursOn!)
        ),
      FriendshipTimelineEntry.kindFirstMessage => (
          Icons.flag_outlined,
          _monthDay(entry.createdAt)
        ),
      _ => (Icons.push_pin_outlined, _monthDay(entry.createdAt)),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color:
                Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
            shape: BoxShape.circle,
            border: Border.all(
                color: Theme.of(context)
                    .colorScheme
                    .primary
                    .withValues(alpha: 0.3)),
          ),
          child: Icon(icon,
              size: 18, color: Theme.of(context).colorScheme.primary),
        ),
        const SizedBox(height: 5),
        Text(
          dayLabel,
          style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 10,
              fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  static String _monthDay(DateTime value) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[value.month - 1]} ${value.day}';
  }
}

/// A shared photo plus its caption. Tapping opens the full-screen viewer.
class _PhotoContent extends StatelessWidget {
  const _PhotoContent({required this.entry, required this.onRemove});

  final FriendshipTimelineEntry entry;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final caption = entry.photoCaption?.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FutureBuilder<String>(
          future: Supa.attachmentUrl(entry.photoPath ?? ''),
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return Container(
                height: 160,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Center(child: BroSpinner(size: 20)),
              );
            }
            if (snapshot.hasError) {
              return Container(
                height: 100,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: Icon(Icons.broken_image_outlined,
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              );
            }
            return GestureDetector(
              onTap: () => _openViewer(context, snapshot.data!),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CachedImage(
                  url: snapshot.data!,
                  height: 200,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  memCacheWidth: 720,
                  errorWidget: Container(
                    height: 120,
                    color:
                        Theme.of(context).colorScheme.surfaceContainerHighest,
                    child: Center(
                      child: Icon(Icons.broken_image_outlined,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        if (caption != null && caption.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            caption,
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 14,
                height: 1.4),
          ),
        ],
        const SizedBox(height: 8),
        Row(
          children: [
            Text(
              _FriendshipDateLabel.formatDate(entry.createdAt),
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 12),
            ),
            const Spacer(),
            if (entry.photoMessageId == null)
              IconButton(
                tooltip: 'Remove photo',
                visualDensity: VisualDensity.compact,
                onPressed: onRemove,
                icon: Icon(Icons.delete_outline,
                    size: 18,
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
          ],
        ),
      ],
    );
  }

  void _openViewer(BuildContext context, String url) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog.fullscreen(
        backgroundColor: Colors.black.withValues(alpha: 0.95),
        child: Stack(
          children: [
            InteractiveViewer(
              maxScale: 4.0,
              child: Center(
                child: CachedImage(url: url, fit: BoxFit.contain),
              ),
            ),
            Positioned(
              top: 24,
              right: 20,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white, size: 28),
                onPressed: () => Navigator.pop(dialogContext),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small helpers shared by the rail and the photo card.
class _FriendshipDateLabel {
  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static String dayLabel(DateTime value) =>
      '${value.day} ${_months[value.month - 1]}';

  static String formatDate(DateTime value) =>
      '${_months[value.month - 1]} ${value.day}, ${value.year}';
}

/// Badge showing who added a timeline entry (you or your friend).
class _OwnerBadge extends StatelessWidget {
  const _OwnerBadge({
    required this.ownerId,
    required this.myId,
  });

  final String ownerId;
  final String myId;

  @override
  Widget build(BuildContext context) {
    final isMe = ownerId == myId;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: isMe
            ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.15)
            : Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isMe
              ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.3)
              : Theme.of(context).colorScheme.outline,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isMe ? Icons.person_outline : Icons.person_add_outlined,
            size: 12,
            color: isMe
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 4),
          Text(
            isMe ? 'Added by you' : 'Added by your friend',
            style: TextStyle(
              color: isMe
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
