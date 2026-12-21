import 'dart:async';

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../models/group.dart';
import '../navigation/app_destinations.dart';
import '../models/profile.dart';
import '../services/groups.dart';
import '../services/supabase.dart';
import '../theme/app_colors.dart' as app_colors;
import '../ui/errors.dart';
import '../ui/motion.dart';
import '../ui/states.dart';
import '../widgets/responsive_app_shell.dart';
import '../widgets/cached_image.dart';
import '../widgets/feature_nudge.dart';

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

  @override
  void initState() {
    super.initState();
    _load();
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
      ]);
      if (!mounted) return;
      final group = results[0] as ChatGroup?;
      final members = (results[1] as List).cast<ChatGroupMember>();
      if (!mounted) return;
      setState(() {
        _group = group;
        _members = members;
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
      final announcements = await Groups._fetchGroupAnnouncements(widget.groupId);
      if (!mounted) return;
      setState(() {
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
      final events = await Groups._fetchGroupEvents(widget.groupId);
      if (!mounted) return;
      setState(() {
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
      final topics = await Groups._fetchGroupTopics(widget.groupId);
      if (!mounted) return;
      setState(() {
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
      final media = await Groups._fetchGroupMedia(widget.groupId);
      if (!mounted) return;
      setState(() {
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
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: destructive
                ? FilledButton.styleFrom(backgroundColor: Colors.red)
                : null,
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

    // Show media picker
    final mediaSelected = await showDialog<bool>(
      context: context,
      builder: (context) => _AnnouncementMediaPicker(),
    );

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
              if (mediaSelected == true) ...[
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
          widget.groupId,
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
    final titleController = TextEditingController();
    final descriptionController = TextEditingController();
    DateTime? startDateTime;
    DateTime? endDateTime;
    String? timezone;
    String? location;
    String? onlineMeetingUrl;
    bool plusOneSupport = false;
    int? attendanceLimit;

    // Show date/time pickers
    final selected = await showDialog<bool>(
      context: context,
      builder: (context) => _GroupEventForm(
        onStartSelected: (date) {
          startDateTime = date;
        },
        onEndSelected: (date) {
          endDateTime = date;
        },
        onTimezoneSelected: (tz) {
          timezone = tz;
        },
        onLocationEntered: (loc) {
          location = loc;
        },
        onOnlineMeetingEntered: (url) {
          onlineMeetingUrl = url;
        },
        onPlusOneToggled: (value) {
          plusOneSupport = value;
        },
        onAttendanceLimitEntered: (limit) {
          attendanceLimit = limit;
        },
      ),
    );

    if (selected == true && startDateTime != null) {
      await _runAction(
        () => Groups.createGroupEvent(
          widget.groupId,
          title: titleController.text,
          description: descriptionController.text,
          startDateTime: startDateTime!,
          endDateTime: endDateTime ?? startDateTime!.add(const Duration(hours: 2)),
          timezone: timezone,
          location: location,
          onlineMeetingUrl: onlineMeetingUrl,
          creatorId: Supa.currentUser?.id ?? '',
          plusOneSupport: plusOneSupport,
          attendanceLimit: attendanceLimit,
        ),
        success: 'Event created',
      );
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
          widget.groupId,
          name: nameController.text.trim(),
          description: descriptionController.text.trim(),
        ),
        success: 'Topic created',
      );
    }
    nameController.dispose();
    descriptionController.dispose();
  }

  /// Switch to a topic
  void _switchTopic(GroupTopic topic) {
    // Navigate to topic-specific chat
    context.push('/groups/${_group!.id}/topic/${topic.id}');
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
                  backgroundImage: _group.avatarUrl == null
                      ? null
                      : cachedImageProvider(_group.avatarUrl),
                  child: _group.avatarUrl == null
                      ? Text(
                          _initials(_group.name),
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        )
                      : null,
                ),
              ),
              if (onChangeAvatar != null)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Material(
                    color: Theme.of(context).colorScheme.primary,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: onChangeAvatar,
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
                  return _EventCard(event: event);
                },
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Active polls
          if (group.activePollCount > 0) ...[
            const Text(
              'Active Polls',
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
                itemCount: _getActivePolls().length,
                itemBuilder: (context, index) {
                  final poll = _getActivePolls()[index];
                  return _PollSummaryCard(poll: poll);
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
            const SizedBox(height: 8),
            _RecentMediaGrid(groupId: widget.groupId),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }

  List<GroupEvent> _getUpcomingEvents() {
    // This would fetch from the stream; for now return empty
    return [];
  }

  List<GroupEvent> _getActivePolls() {
    // This would fetch active polls; for now return empty
    return [];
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
}