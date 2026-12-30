import 'dart:async';

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Presence;

import '../models/group.dart';
import '../models/group_pulse_models.dart';
import '../models/profile.dart';
import '../navigation/navigation_controller.dart';
import '../services/groups.dart';
import '../services/supabase.dart';
import '../theme/app_colors.dart' as app_colors;
import '../ui/errors.dart';
import '../widgets/cached_image.dart';
import '../widgets/button_anchor_menu.dart';
import '../widgets/hold_to_delete_button.dart';
import '../widgets/notification_action.dart';
import 'chat/widgets/avatar.dart';

class GroupDetailScreen extends StatefulWidget {
  final String groupId;

  /// When true, renders only the detail body for the wide desktop workspace.
  final bool embedded;

  const GroupDetailScreen({
    super.key,
    required this.groupId,
    this.embedded = false,
  });

  @override
  State<GroupDetailScreen> createState() => _GroupDetailScreenState();
}

class _GroupDetailScreenState extends State<GroupDetailScreen> {
  ChatGroup? _group;
  List<ChatGroupMember> _members = [];
  List<GroupPendingInvite> _invites = [];
  bool _isLoading = true;
  bool _busy = false;
  String? _error;
  StreamSubscription<void>? _changesSub;
  StreamSubscription<List<GroupAnnouncement>>? _announcementsSub;
  StreamSubscription<List<GroupEvent>>? _eventsSub;
  StreamSubscription<List<GroupTopic>>? _topicsSub;
  StreamSubscription<List<GroupMedia>>? _mediaSub;
  List<GroupAnnouncement> _announcements = [];
  List<GroupEvent> _events = [];
  List<GroupTopic> _topics = [];
  List<GroupMedia> _media = [];

  @override
  void initState() {
    super.initState();
    _load();
    _loadAnnouncements(showSpinner: false);
    _loadEvents(showSpinner: false);
    _loadTopics(showSpinner: false);
    _loadMedia(showSpinner: false);
    _changesSub = Groups.watchGroupChanges(widget.groupId).listen((_) {
      if (mounted) unawaited(_load(showSpinner: false));
    });
    _announcementsSub =
        Groups.watchGroupAnnouncements(widget.groupId).listen((_) {
      if (mounted) unawaited(_loadAnnouncements(showSpinner: false));
    });
    _eventsSub = Groups.watchGroupEvents(widget.groupId).listen((_) {
      if (mounted) unawaited(_loadEvents(showSpinner: false));
    });
    _topicsSub = Groups.watchGroupTopics(widget.groupId).listen((_) {
      if (mounted) unawaited(_loadTopics(showSpinner: false));
    });
    _mediaSub = Groups.watchGroupMedia(widget.groupId).listen((_) {
      if (mounted) unawaited(_loadMedia(showSpinner: false));
    });
  }

  @override
  void dispose() {
    _changesSub?.cancel();
    _announcementsSub?.cancel();
    _eventsSub?.cancel();
    _topicsSub?.cancel();
    _mediaSub?.cancel();
    super.dispose();
  }

  Future<void> _load({bool showSpinner = true}) async {
    if (!mounted) return;
    if (showSpinner) setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        Groups.getGroup(widget.groupId),
        Groups.getGroupMembers(widget.groupId),
        Groups.invitesForGroup(widget.groupId),
      ]);
      if (!mounted) return;
      final group = results[0] as ChatGroup?;
      final members = (results[1] as List).cast<ChatGroupMember>();
      final invites = (results[2] as List).cast<GroupPendingInvite>();
      if (!mounted) return;
      setState(() {
        _group = group;
        _members = members;
        _invites = invites;
        _isLoading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _loadAnnouncements({bool showSpinner = true}) async {
    if (!mounted) return;
    if (showSpinner) setState(() => _isLoading = true);
    try {
      final announcements = await Groups.fetchGroupAnnouncements(widget.groupId);
      if (!mounted) return;
      setState(() {
        _announcements = announcements;
        _isLoading = false;
      });
      // Handle announcements updates silently
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _loadEvents({bool showSpinner = true}) async {
    if (!mounted) return;
    if (showSpinner) setState(() => _isLoading = true);
    try {
      final events = await Groups.fetchGroupEvents(widget.groupId);
      if (!mounted) return;
      setState(() {
        _events = events;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _loadTopics({bool showSpinner = true}) async {
    if (!mounted) return;
    if (showSpinner) setState(() => _isLoading = true);
    try {
      final topics = await Groups.fetchGroupTopics(widget.groupId);
      if (!mounted) return;
      setState(() {
        _topics = topics;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _loadMedia({bool showSpinner = true}) async {
    if (!mounted) return;
    if (showSpinner) setState(() => _isLoading = true);
    try {
      final media = await Groups.fetchGroupMedia(widget.groupId);
      if (!mounted) return;
      setState(() {
        _media = media;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _runAction(Future<void> Function() action,
      {String? success}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      if (success != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(success)),
        );
      }
      await _load(showSpinner: false);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyErrorMessage(e))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String message,
      {String confirmLabel = 'Confirm', bool destructive = false}) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          destructive
              ? HoldToDeleteButton(
                  label: confirmLabel,
                  semanticsLabel: 'Hold to $confirmLabel',
                  onConfirm: () => Navigator.pop(context, true),
                )
              : FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(confirmLabel),
                ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _editGroup() async {
    final group = _group;
    if (group == null) return;
    final nameController = TextEditingController(text: group.name);
    final descriptionController =
        TextEditingController(text: group.description ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit Group'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                autofocus: true,
                maxLength: 100,
                decoration: const InputDecoration(
                  labelText: 'Group Name *',
                  border: OutlineInputBorder(),
                ),
                maxLines: 1,
                textCapitalization: TextCapitalization.sentences,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: descriptionController,
                maxLines: 3,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  border: OutlineInputBorder(),
                ),
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (nameController.text.trim().isEmpty) return;
              Navigator.pop(context, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved == true) {
      await _runAction(
        () => Groups.updateGroup(
          group.id,
          name: nameController.text.trim(),
          description: descriptionController.text.trim(),
        ),
        success: 'Group updated',
      );
    }
    nameController.dispose();
    descriptionController.dispose();
  }

  Future<void> _changeAvatar() async {
    final group = _group;
    if (group == null) return;
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
      if (file == null || !mounted) return;
      final Uint8List bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() => _busy = true);
      final newPath = await Groups.uploadAvatar(group.id, bytes);
      try {
        await Groups.updateGroup(group.id, avatarPath: newPath);
      } catch (_) {
        await Groups.deleteAvatar(newPath);
        rethrow;
      }
      final oldPath = group.avatarPath;
      if (oldPath != null && oldPath.isNotEmpty) {
        await Groups.deleteAvatar(oldPath);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Group photo updated')),
      );
      await _load(showSpinner: false);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                'Could not update group photo: ${friendlyErrorMessage(e)}')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _inviteMember() async {
    final profile = await showDialog<Profile>(
      context: context,
      builder: (_) => const _UserPickerDialog(),
    );
    if (profile == null || !mounted) return;
    await _runAction(
      () => Groups.invite(widget.groupId, profile.id),
      success: 'Invitation sent to ${profile.label}',
    );
  }

  Future<void> _revokeInvite(GroupPendingInvite invite) async {
    if (!await _confirm(
      'Cancel invitation?',
      '${invite.inviteeName} will no longer be able to join using this invitation.',
      confirmLabel: 'Cancel invite',
      destructive: true,
    )) {
      return;
    }
    await _runAction(
      () => Groups.revokeInvite(invite.inviteId),
      success: 'Invitation cancelled',
    );
  }

  Future<void> _removeMember(ChatGroupMember member) async {
    if (!await _confirm(
      'Remove member?',
      'Remove ${member.displayName} from ${_group?.name ?? 'this group'}?',
      confirmLabel: 'Remove',
      destructive: true,
    )) {
      return;
    }
    await _runAction(
      () => Groups.removeMember(widget.groupId, member.userId),
      success: '${member.displayName} was removed',
    );
  }

  Future<void> _setRole(ChatGroupMember member, String role) async {
    await _runAction(
      () => Groups.setMemberRole(widget.groupId, member.userId, role),
      success: role == 'admin'
          ? '${member.displayName} is now an admin'
          : '${member.displayName} is now a member',
    );
  }

  Future<void> _transferOwnership(ChatGroupMember member) async {
    if (!await _confirm(
      'Transfer ownership?',
      'Make ${member.displayName} the owner of ${_group?.name ?? 'this group'}? You will become an admin and will no longer be able to delete the group or manage admin roles.',
      confirmLabel: 'Transfer',
    )) {
      return;
    }
    await _runAction(
      () => Groups.transferOwnership(widget.groupId, member.userId),
      success: 'Ownership transferred to ${member.displayName}',
    );
  }

  Future<void> _leaveGroup() async {
    final group = _group;
    if (group == null) return;
    if (!await _confirm(
      'Leave group?',
      'Leave ${group.name}? You will stop receiving its messages and will need a new invitation to rejoin.',
      confirmLabel: 'Leave',
      destructive: true,
    )) {
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await Groups.leaveGroup(group.id);
      if (!mounted) return;
      context.go('/groups');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyErrorMessage(e))),
      );
      setState(() => _busy = false);
    }
  }

  Future<void> _deleteGroup() async {
    final group = _group;
    if (group == null) return;
    if (!await _confirm(
      'Delete Group',
      'Delete "${group.name}" and its conversation for everyone? This cannot be undone.',
      confirmLabel: 'Delete',
      destructive: true,
    )) {
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await Groups.deleteGroup(group.id);
      if (!mounted) return;
      context.go('/groups');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyErrorMessage(e))),
      );
      setState(() => _busy = false);
    }
  }

  /// Publish a new announcement
  Future<void> _publishAnnouncement() async {
    final contentController = TextEditingController();
    final titleController = TextEditingController();
    String? mediaPath;
    String? mediaType;

    // Show media picker (optional). Returns null when skipped/cancelled.
    final mediaSelected = await showDialog<(String, String)?>(
      context: context,
      builder: (context) =>
          _AnnouncementMediaPicker(groupId: widget.groupId),
    );
    if (!mounted) return;
    if (mediaSelected != null) {
      mediaPath = mediaSelected.$1;
      mediaType = mediaSelected.$2;
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Publish Announcement'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleController,
                decoration: const InputDecoration(
                  labelText: 'Title (optional)',
                  border: OutlineInputBorder(),
                ),
                maxLines: 1,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: contentController,
                decoration: const InputDecoration(
                  labelText: 'Announcement content *',
                  border: OutlineInputBorder(),
                ),
                maxLines: 5,
              ),
              if (mediaSelected != null) ...[
                const SizedBox(height: 8),
                ListTile(
                  leading: const Icon(Icons.image),
                  title: const Text('Add media'),
                  onTap: () async {
                    // Handle media selection
                    Navigator.pop(context, true);
                  },
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (contentController.text.trim().isEmpty) return;
              Navigator.pop(context, true);
            },
            child: const Text('Publish'),
          ),
        ],
      ),
    );
    if (saved == true) {
      await _runAction(
        () => Groups.createAnnouncement(
          groupId: widget.groupId,
          title: titleController.text.trim(),
          content: contentController.text.trim(),
          mediaPath: mediaPath,
          mediaType: mediaType,
        ),
        success: 'Announcement published',
      );
    }
    titleController.dispose();
    contentController.dispose();
  }

  /// Acknowledge an announcement
  Future<void> _acknowledgeAnnouncement(String announcementId) async {
    await _runAction(
      () => Groups.acknowledgeAnnouncement(widget.groupId, announcementId),
      success: 'You have acknowledged this announcement',
    );
  }

  /// Create a new group event
  Future<void> _createGroupEvent() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => _GroupEventForm(
        groupId: widget.groupId,
        creatorId: Supa.currentUser?.id ?? '',
        onCreated: () => _load(showSpinner: false),
      ),
    );
    if (saved == true) {
      await _load(showSpinner: false);
    }
  }

  /// RSVP to an event
  Future<void> _rsvpEvent(String eventId, RSVPState rsvpState) async {
    await _runAction(
      () => Groups.setEventRsvp(widget.groupId, eventId, rsvpState),
      success: 'RSVP updated',
    );
  }

  /// Create a new discussion topic
  Future<void> _createTopic() async {
    final nameController = TextEditingController();
    final descriptionController = TextEditingController();

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create Topic'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: const InputDecoration(
                  labelText: 'Topic name *',
                  border: OutlineInputBorder(),
                ),
                maxLines: 1,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: descriptionController,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                  border: OutlineInputBorder(),
                ),
                maxLines: 2,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (nameController.text.trim().isEmpty) return;
              Navigator.pop(context, true);
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (saved == true) {
      await _runAction(
        () => Groups.createGroupTopic(
          groupId: widget.groupId,
          name: nameController.text.trim(),
          description: descriptionController.text.trim(),
        ),
        success: 'Topic created',
      );
    }
    nameController.dispose();
    descriptionController.dispose();
  }

  /// Show a topic's details. Topics are standalone `group_topics` records
  /// (not separate conversations), so we present a detail sheet rather than
  /// pushing a nonexistent `/topic/:id` route.
  void _switchTopic(GroupTopic topic) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.tag, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '#${topic.name}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              if (topic.description != null && topic.description!.isNotEmpty) ...
              [
                const SizedBox(height: 12),
                Text(topic.description!),
              ],
              if (topic.pinnedMessageId != null) ...
              [
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.push_pin, size: 16),
                    const SizedBox(width: 6),
                    const Text('Pinned message'),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Text('${topic.messageCount} messages'),
                  if (topic.unreadCount > 0) ...[
                    const SizedBox(width: 12),
                    Text('• $topic.unreadCount unread'),
                  ],
                ],
              ),
              const SizedBox(height: 20),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Build the group header with pulse overview
  Widget _buildGroupPulseHeader(BuildContext context) {
    final group = _group;
    if (group == null) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Group avatar
          Stack(
            children: [
              GestureDetector(
                onTap: () => _changeAvatar(),
                child: CircleAvatar(
                  radius: 44,
                  backgroundColor: app_colors.P.surfaceHigh,
                  backgroundImage: group.avatarPath == null
                      ? null
                      : cachedImageProvider(group.avatarPath!),
                  child: group.avatarPath == null
                      ? Text(
                          _initials(group.name),
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        )
                      : null,
                ),
              ),
              Positioned(
                  right: 0,
                  bottom: 0,
                  child: Material(
                    color: Theme.of(context).colorScheme.primary,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _changeAvatar,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(Icons.camera_alt,
                            size: 16,
                            color: Theme.of(context).colorScheme.onPrimary),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          // Group name
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  group.name,
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
              ),
              if (group.isAdmin) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Edit group',
                  onPressed: _editGroup,
                  icon: const Icon(Icons.edit_outlined, size: 20),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          // Description
          if (group.description?.isNotEmpty == true) ...[
            Text(
              group.description!,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
              textAlign: TextAlign.center,
            ),
          ],
          const SizedBox(height: 8),
          // Member count and status
          Text(
            '${group.memberCount} ${group.memberCount == 1 ? 'member' : 'members'} · Private group',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 16),
          // Pulse overview chips
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              // Events chip
              Chip(
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.calendar_today, size: 12),
                    const SizedBox(width: 4),
                    Text(
                      '${group.eventCount} events',
                      style: const TextStyle(fontSize: 10),
                    ),
                  ],
                ),
                side: BorderSide.none,
                backgroundColor: app_colors.P.primary.withValues(alpha: 0.1),
              ),
              // Polls chip
              Chip(
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.poll, size: 12),
                    const SizedBox(width: 4),
                    Text(
                      '${group.activePollCount} polls',
                      style: const TextStyle(fontSize: 10),
                    ),
                  ],
                ),
                side: BorderSide.none,
                backgroundColor: app_colors.P.primary.withValues(alpha: 0.1),
              ),
              // Topics chip
              Chip(
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.topic, size: 12),
                    const SizedBox(width: 4),
                    Text(
                      '${group.topicCount} topics',
                      style: const TextStyle(fontSize: 10),
                    ),
                  ],
                ),
                side: BorderSide.none,
                backgroundColor: app_colors.P.primary.withValues(alpha: 0.1),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPulseOverview() {
    final group = _group;
    if (group == null) return const SizedBox.shrink();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Upcoming events
          if (group.eventCount > 0) ...[
            const Text(
              'Upcoming Events',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Colors.black87,
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 100,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: _getUpcomingEvents().length,
                itemBuilder: (context, index) {
                  final event = _getUpcomingEvents()[index];
                  return _EventCard(event: event, onRsvp: _rsvpEvent);
                },
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Announcements
          if (group.isAnnouncementEnabled) ...[
            const Text(
              'Recent Announcements',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Colors.black87,
              ),
            ),
            const SizedBox(height: 8),
            _AnnouncementsList(
              groupId: widget.groupId,
              announcements: _announcements,
              onAcknowledge: _acknowledgeAnnouncement,
            ),
            const SizedBox(height: 16),
          ],

          // Topics
          if (group.topicCount > 0) ...[
            const Text(
              'Discussion Topics',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Colors.black87,
              ),
            ),
            const SizedBox(height: 8),
            _TopicsList(
              groupId: widget.groupId,
              topics: _topics,
              onTopicSelected: _switchTopic,
            ),
            const SizedBox(height: 16),
          ],

          // Recent media
          const Text(
            'Recent Media',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 8),
          _RecentMediaGrid(groupId: widget.groupId, media: _media),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  List<GroupEvent> _getUpcomingEvents() {
    final now = DateTime.now();
    return _events
        .where((e) => !e.cancelled && e.startDateTime.isAfter(now))
        .toList()
      ..sort((a, b) => a.startDateTime.compareTo(b.startDateTime));
  }

  /// Build members section
  Widget _buildMembersSection() {
    final me = Supa.currentUser?.id;
    final group = _group;

    if (group == null) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Members (${_members.length})',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          for (final entry in _members.asMap().entries)
            _MemberPulseTile(
              member: entry.value,
              isMe: entry.value.userId == me,
              group: group,
              busy: _busy,
              onRemove: () => _removeMember(entry.value),
              onSetRole: (role) => _setRole(entry.value, role),
              onTransfer: () => _transferOwnership(entry.value),
              onAcknowledge: (annId) => _acknowledgeAnnouncement(annId),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading && _group == null) {
      const body = Center(child: CircularProgressIndicator());
      return widget.embedded ? body : _standaloneState(body);
    }
    if (_error != null && _group == null) {
      final body = _ErrorView(
        message: _error!,
        onRetry: () => _load(showSpinner: false),
      );
      return widget.embedded ? body : _standaloneState(body);
    }
    final group = _group;
    if (group == null) {
      final body = _ErrorView(
        message: 'This group is unavailable.',
        onRetry: () => _load(showSpinner: false),
      );
      return widget.embedded ? body : _standaloneState(body);
    }

    final body = _buildBody(group);
    if (widget.embedded) return body;
    final wide = MediaQuery.sizeOf(context).width >= app_colors.adaptiveBreakpoint;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => NavigationController.backTo(context, '/groups')),
        title: Text(group.name),
        actions: [
          const NotificationAction(),
          IconButton(
            tooltip: 'Invite member',
            icon: const Icon(Icons.person_add_outlined),
            onPressed: _inviteMember,
          ),
          if (wide) ...[
            IconButton(
              tooltip: 'Create event',
              icon: const Icon(Icons.event_outlined),
              onPressed: _createGroupEvent,
            ),
            IconButton(
              tooltip: 'Create topic',
              icon: const Icon(Icons.topic_outlined),
              onPressed: _createTopic,
            ),
            IconButton(
              tooltip: 'Publish announcement',
              icon: const Icon(Icons.campaign_outlined),
              onPressed: _publishAnnouncement,
            ),
          ],
          ButtonAnchorMenu<String>(
            tooltip: 'More group options',
            items: [
              if (!wide) ...[
                AnchoredMenuItem<String>(
                  value: 'event', label: 'Create event', icon: Icons.event_outlined),
                AnchoredMenuItem<String>(
                  value: 'topic', label: 'Create topic', icon: Icons.topic_outlined),
                AnchoredMenuItem<String>(
                  value: 'announcement', label: 'Publish announcement', icon: Icons.campaign_outlined),
              ],
              AnchoredMenuItem<String>(
                value: 'edit', label: 'Edit group', icon: Icons.edit_outlined),
              AnchoredMenuItem<String>(
                value: 'settings', label: 'Group settings', icon: Icons.settings_outlined),
              if (group.myRole == 'owner' || group.myRole == 'admin')
                AnchoredMenuItem<String>(
                  value: 'leave', label: 'Leave group', icon: Icons.logout),
              if (group.myRole == 'owner')
                AnchoredMenuItem<String>(
                  value: 'delete', label: 'Delete group', icon: Icons.delete_outline,
                  destructive: true),
            ],
            onSelected: (v) {
              switch (v) {
                case 'event':
                  _createGroupEvent();
                  break;
                case 'topic':
                  _createTopic();
                  break;
                case 'announcement':
                  _publishAnnouncement();
                  break;
                case 'edit':
                  _editGroup();
                  break;
                case 'settings':
                  _openSettings();
                  break;
                case 'leave':
                  _leaveGroup();
                  break;
                case 'delete':
                  _deleteGroup();
                  break;
              }
            },
          ),
        ],
      ),
      body: body,
    );
  }

  Widget _standaloneState(Widget body) => Scaffold(
    appBar: AppBar(
      leading: BackButton(onPressed: () => NavigationController.backTo(context, '/groups')),
      title: const Text('Group'),
      actions: const [NotificationAction()],
    ),
    body: body,
  );

  Widget _buildBody(ChatGroup group) {
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _buildGroupPulseHeader(context),
              const SizedBox(height: 16),
              _buildPulseOverview(),
              const SizedBox(height: 16),
              _buildMembersSection(),
              if (_invites.isNotEmpty) ...[
                const SizedBox(height: 16),
                _buildInvitesSection(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInvitesSection() {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.outline.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Pending invites (${_invites.length})',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          for (final invite in _invites)
            ListTile(
              dense: true,
              leading: const Icon(Icons.person_add_alt_1_outlined),
              title: Text(invite.inviteeName),
              subtitle: Text('Pending invitation'),
              trailing: TextButton(
                onPressed: () => _revokeInvite(invite),
                child: const Text('Cancel'),
              ),
            ),
        ],
      ),
    );
  }

  void _openSettings() {
    final group = _group;
    if (group == null) return;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Group settings'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit group'),
              onTap: () {
                Navigator.pop(context);
                _editGroup();
              },
            ),
            if (group.myRole == 'owner' || group.myRole == 'admin')
              ListTile(
                leading: const Icon(Icons.logout),
                title: const Text('Leave group'),
                onTap: () {
                  Navigator.pop(context);
                  _leaveGroup();
                },
              ),
            if (group.myRole == 'owner')
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: const Text('Delete group', style: TextStyle(color: Colors.red)),
                onTap: () {
                  Navigator.pop(context);
                  _deleteGroup();
                },
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first.substring(0, parts.first.length.clamp(0, 2)).toUpperCase();
    }
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }
}

/// A placeholder used while the group is loading or has errored.
class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 40),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}

/// An upcoming event row with RSVP actions.
class _EventCard extends StatelessWidget {
  const _EventCard({required this.event, required this.onRsvp});

  final GroupEvent event;
  final void Function(String, RSVPState) onRsvp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dateStr = MaterialLocalizations.of(context).formatMediumDate(event.startDateTime);
    return Container(
      width: 220,
      margin: const EdgeInsets.only(right: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            event.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          Text(dateStr, style: theme.textTheme.bodySmall),
          if (event.location != null && event.location!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(Icons.place, size: 14),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    event.location!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton(
                onPressed: () => onRsvp(event.id, RSVPState.going),
                child: const Text('Going'),
              ),
              TextButton(
                onPressed: () => onRsvp(event.id, RSVPState.maybe),
                child: const Text('Maybe'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// Renders an announcement's media thumbnail when available, or a neutral
// icon otherwise.
class _AnnouncementMedia extends StatelessWidget {
  const _AnnouncementMedia({this.mediaPath, this.mediaType});

  final String? mediaPath;
  final String? mediaType;

  @override
  Widget build(BuildContext context) {
    final path = mediaPath?.trim();
    final isImage = mediaType == 'image' &&
        path != null &&
        !path.startsWith('http://') &&
        !path.startsWith('https://');
    if (isImage) {
      final url = Supa.client.storage
          .from('avatars')
          .getPublicUrl(path);
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(
          url,
          width: 40,
          height: 40,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const Icon(
              Icons.notifications_active_outlined, size: 20),
        ),
      );
    }
    final icon = mediaType == 'video'
        ? Icons.videocam_outlined
        : mediaType == 'file'
            ? Icons.insert_drive_file_outlined
            : Icons.notifications_active_outlined;
    return Icon(icon, size: 20);
  }
}

/// A scrollable list of recent announcements with acknowledge state.
class _AnnouncementsList extends StatelessWidget {
  const _AnnouncementsList({
    required this.groupId,
    this.announcements,
    required this.onAcknowledge,
  });

  final String groupId;
  final List<GroupAnnouncement>? announcements;
  final ValueChanged<String> onAcknowledge;

  @override
  Widget build(BuildContext context) {
    final list = announcements;
    if (list != null) {
      return _buildList(list);
    }
    return FutureBuilder<List<GroupAnnouncement>>(
      future: Groups.fetchGroupAnnouncements(groupId),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()));
        }
        return _buildList(snapshot.data ?? const <GroupAnnouncement>[]);
      },
    );
  }

  Widget _buildList(List<GroupAnnouncement> list) {
    if (list.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final a in list.take(5))
          ListTile(
            dense: true,
            leading: _AnnouncementMedia(
              mediaPath: a.mediaPath,
              mediaType: a.mediaType,
            ),
            title: Text(a.title ?? 'Announcement'),
            subtitle: Text(a.content, maxLines: 2, overflow: TextOverflow.ellipsis),
            trailing: TextButton(
              onPressed: () => onAcknowledge(a.id),
              child: const Text('Acknowledge'),
            ),
          ),
      ],
    );
  }
}

/// A list of discussion topics; selecting one navigates to its chat.
class _TopicsList extends StatelessWidget {
  const _TopicsList({
    required this.groupId,
    this.topics,
    required this.onTopicSelected,
  });

  final String groupId;
  final List<GroupTopic>? topics;
  final ValueChanged<GroupTopic> onTopicSelected;

  @override
  Widget build(BuildContext context) {
    final list = topics;
    if (list != null) return _buildChips(list);
    return FutureBuilder<List<GroupTopic>>(
      future: Groups.fetchGroupTopics(groupId),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()));
        }
        return _buildChips(snapshot.data ?? const <GroupTopic>[]);
      },
    );
  }

  Widget _buildChips(List<GroupTopic> list) {
    if (list.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final t in list.take(8))
          ActionChip(
            avatar: t.isGeneral ? const Icon(Icons.tag, size: 18) : null,
            label: Text('#${t.name}'),
            onPressed: () => onTopicSelected(t),
          ),
      ],
    );
  }
}

/// A grid of recent media items from the group.
class _RecentMediaGrid extends StatelessWidget {
  const _RecentMediaGrid({required this.groupId, this.media});

  final String groupId;
  final List<GroupMedia>? media;

  @override
  Widget build(BuildContext context) {
    final list = media;
    if (list != null) return _buildGrid(list);
    return FutureBuilder<List<GroupMedia>>(
      future: Groups.fetchGroupMedia(groupId),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
        }
        return _buildGrid(snapshot.data ?? const <GroupMedia>[]);
      },
    );
  }

  Widget _buildGrid(List<GroupMedia> list) {
    if (list.isEmpty) return const SizedBox.shrink();
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemCount: list.take(9).length,
      itemBuilder: (context, index) {
        final media = list[index];
        return _MediaTile(media: media);
      },
    );
  }
}

class _MediaTile extends StatelessWidget {
  const _MediaTile({required this.media});

  final GroupMedia media;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Icon(Icons.image_outlined, size: 28),
    );
  }
}

/// A member row with role actions.
class _MemberPulseTile extends StatelessWidget {
  const _MemberPulseTile({
    required this.member,
    required this.isMe,
    required this.group,
    required this.busy,
    required this.onRemove,
    required this.onSetRole,
    required this.onTransfer,
    required this.onAcknowledge,
  });

  final ChatGroupMember member;
  final bool isMe;
  final ChatGroup group;
  final bool busy;
  final VoidCallback onRemove;
  final ValueChanged<String> onSetRole;
  final VoidCallback onTransfer;
  final ValueChanged<String> onAcknowledge;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      leading: Avatar(
        name: member.displayName.isNotEmpty
            ? member.displayName.substring(0, 1).toUpperCase()
            : '?',
        url: member.avatarUrl,
        digitalConfig: member.avatarConfig,
        size: 40,
      ),
      title: Text(member.displayName),
      subtitle: Text('@${member.username} · ${member.role}'),
      trailing: busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : ButtonAnchorMenu<String>(
              tooltip: 'Member options',
              items: [
                if (member.role != 'admin')
                  AnchoredMenuItem<String>(
                    value: 'admin', label: 'Make admin', icon: Icons.admin_panel_settings_outlined),
                if (member.role != 'member')
                  AnchoredMenuItem<String>(
                    value: 'member', label: 'Make member', icon: Icons.person_outline),
                if (member.userId != group.ownerId)
                  AnchoredMenuItem<String>(
                    value: 'transfer', label: 'Transfer ownership', icon: Icons.swap_horiz),
                if (member.userId != group.ownerId)
                  AnchoredMenuItem<String>(
                    value: 'remove', label: 'Remove', icon: Icons.remove_circle_outline,
                    destructive: true),
              ],
              onSelected: (v) {
                if (v == 'remove') onRemove();
                if (v == 'admin') onSetRole('admin');
                if (v == 'member') onSetRole('member');
                if (v == 'transfer') onTransfer();
              },
            ),
    );
  }
}

/// Dialog for creating a group event, collecting all fields.
class _GroupEventForm extends StatefulWidget {
  const _GroupEventForm({
    required this.groupId,
    required this.creatorId,
    required this.onCreated,
  });

  final String groupId;
  final String creatorId;
  final VoidCallback onCreated;

  @override
  State<_GroupEventForm> createState() => _GroupEventFormState();
}

class _GroupEventFormState extends State<_GroupEventForm> {
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _locationController = TextEditingController();
  final _urlController = TextEditingController();
  final _attendanceController = TextEditingController();

  DateTime? _start;
  DateTime? _end;
  String? _timezone;
  bool _plusOne = false;

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _locationController.dispose();
    _urlController.dispose();
    _attendanceController.dispose();
    super.dispose();
  }

  Future<void> _pickStart() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _start ?? DateTime.now(),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_start ?? DateTime.now()),
    );
    if (time == null || !mounted) return;
    setState(() {
      _start = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
      _end ??= _start!.add(const Duration(hours: 2));
    });
  }

  Future<void> _pickEnd() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _end ?? _start ?? DateTime.now(),
      firstDate: _start ?? DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_end ?? _start ?? DateTime.now()),
    );
    if (time == null || !mounted) return;
    setState(() {
      _end = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    });
  }

  Future<void> _submit() async {
    final start = _start;
    if (start == null) return;
    final end = _end ?? start.add(const Duration(hours: 2));
    final limit = int.tryParse(_attendanceController.text.trim());
    await Groups.createGroupEvent(
      groupId: widget.groupId,
      title: _titleController.text.trim(),
      description: _descriptionController.text.trim(),
      startDateTime: start,
      endDateTime: end,
      timezone: _timezone,
      location: _locationController.text.trim().isEmpty ? null : _locationController.text.trim(),
      onlineMeetingUrl: _urlController.text.trim().isEmpty ? null : _urlController.text.trim(),
      creatorId: widget.creatorId,
      plusOneSupport: _plusOne,
      attendanceLimit: limit,
    );
    widget.onCreated();
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create event'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(labelText: 'Title *'),
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _descriptionController,
              decoration: const InputDecoration(labelText: 'Description'),
              maxLines: 2,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickStart,
                    icon: const Icon(Icons.event, size: 18),
                    label: Text(_start == null ? 'Start' : MaterialLocalizations.of(context).formatMediumDate(_start!)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickEnd,
                    icon: const Icon(Icons.event, size: 18),
                    label: Text(_end == null ? 'End' : MaterialLocalizations.of(context).formatMediumDate(_end!)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _locationController,
              decoration: const InputDecoration(labelText: 'Location'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _urlController,
              decoration: const InputDecoration(labelText: 'Online meeting URL'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _attendanceController,
              decoration: const InputDecoration(labelText: 'Attendance limit (optional)'),
              keyboardType: TextInputType.number,
            ),
            SwitchListTile(
              value: _plusOne,
              onChanged: (v) => setState(() => _plusOne = v),
              title: const Text('Plus-one support'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Create'),
        ),
      ],
    );
  }
}

/// Dialog to pick a user to invite to the group.
class _UserPickerDialog extends StatefulWidget {
  const _UserPickerDialog();

  @override
  State<_UserPickerDialog> createState() => _UserPickerDialogState();
}

class _UserPickerDialogState extends State<_UserPickerDialog> {
  final _controller = TextEditingController();
  List<Profile> _results = const [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onQueryChanged);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onQueryChanged() async {
    final query = _controller.text.trim();
    if (query.isEmpty) {
      setState(() => _results = const []);
      return;
    }
    setState(() => _loading = true);
    try {
      final results = await Supa.searchUsers(query, limit: 20);
      if (!mounted) return;
      setState(() {
        _results = results;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Invite a member'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Search by name or username',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              SizedBox(
                height: 300,
                child: ListView(
                  children: [
                    for (final p in _results)
                      ListTile(
                        leading: Avatar(
                          name: p.label.isNotEmpty
                              ? p.label.substring(0, 1).toUpperCase()
                              : '?',
                          url: p.avatarUrl,
                          digitalConfig: p.avatarConfig,
                          size: 40,
                        ),
                        title: Text(p.label),
                        subtitle: Text('@${p.username}'),
                        onTap: () => Navigator.pop(context, p),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

// Picks media to attach to a new announcement and uploads it, returning
// (storagePath, mediaType). Shows a simple dialog with Image/Video/File
// options plus a Skip action. Returns null when the user cancels.
class _AnnouncementMediaPicker extends StatefulWidget {
  const _AnnouncementMediaPicker({required this.groupId});

  final String groupId;

  @override
  State<_AnnouncementMediaPicker> createState() =>
      _AnnouncementMediaPickerState();
}

class _AnnouncementMediaPickerState
    extends State<_AnnouncementMediaPicker> {
  bool _busy = false;

  Future<(String, String)?> _pickAndUpload(ImageSource source,
      {required bool isVideo}) async {
    final picker = ImagePicker();
    final XFile? file = isVideo
        ? await picker.pickVideo(source: source)
        : await picker.pickImage(source: source);
    if (file == null) return null;
    if (!mounted) return null;
    setState(() => _busy = true);
    try {
      final bytes = await file.readAsBytes();
      final ext = _extFor(file.path);
      final path =
          'announcements/${widget.groupId}/${DateTime.now().microsecondsSinceEpoch}-$ext';
      await Supa.client.storage
          .from('avatars')
          .uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(
          cacheControl: '3600',
          contentType: _mimeFor(file.path),
        ),
      );
      return (path, isVideo ? 'video' : 'image');
    } catch (e) {
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not attach media: $e')),
      );
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _extFor(String path) {
    final m = RegExp(r'\.([A-Za-z0-9]+)$').firstMatch(path);
    return m?.group(1)?.toLowerCase() ?? 'bin';
  }

  static String _mimeFor(String path) {
    final e = path.toLowerCase();
    if (e.endsWith('.png')) return 'image/png';
    if (e.endsWith('.gif')) return 'image/gif';
    if (e.endsWith('.webp')) return 'image/webp';
    if (e.endsWith('.mp4')) return 'video/mp4';
    if (e.endsWith('.mov')) return 'video/quicktime';
    if (e.endsWith('.webm')) return 'video/webm';
    return 'application/octet-stream';
  }

  Future<void> _open(ImageSource source, {required bool isVideo}) async {
    final result = await _pickAndUpload(source, isVideo: isVideo);
    if (!mounted) return;
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add media'),
      content: _busy
          ? const SizedBox(
              height: 60,
              child: Center(child: CircularProgressIndicator()),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.image_outlined),
                  title: const Text('Photo'),
                  onTap: () => _open(ImageSource.gallery, isVideo: false),
                ),
                ListTile(
                  leading: const Icon(Icons.videocam_outlined),
                  title: const Text('Video'),
                  onTap: () => _open(ImageSource.gallery, isVideo: true),
                ),
              ],
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Skip'),
        ),
      ],
    );
  }
}