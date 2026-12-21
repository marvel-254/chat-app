import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../models/group.dart';
import '../navigation/app_destinations.dart';
import '../models/profile.dart';
import '../services/groups.dart';
import '../services/supabase.dart';
import '../theme/app_colors.dart' as app_colors;
import '../ui/bro_components.dart';
import '../ui/errors.dart';
import '../ui/motion.dart';
import '../ui/states.dart';
import '../widgets/responsive_app_shell.dart';
import '../widgets/cached_image.dart';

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

  @override
  void initState() {
    super.initState();
    _load();
    _changesSub = Groups.watchGroupChanges(widget.groupId).listen((_) {
      if (mounted) unawaited(_load(showSpinner: false));
    });
  }

  @override
  void dispose() {
    _changesSub?.cancel();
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
      final invites = await Groups.invitesForGroup(widget.groupId);
      if (!mounted) return;
      setState(() {
        _group = group;
        _members = (results[1] as List).cast<ChatGroupMember>();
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

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) return _buildBody(context, embedded: true);
    return ResponsiveAppShell(
      title: _group?.name ?? 'Group',
      navIndex: AppNav.groups,
      showBottomNavigation: false,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () =>
            context.canPop() ? context.pop() : context.go('/groups'),
      ),
      body: _buildBody(context, embedded: false),
    );
  }

  Widget _buildBody(BuildContext context, {required bool embedded}) {
    if (_isLoading) return const AppLoader();
    if (_error != null) {
      return AppErrorState(
        title: "We couldn't load this group",
        detail: _error!,
        onRetry: _load,
      );
    }
    final group = _group;
    if (group == null) {
      return AppEmptyState(
        icon: Icons.group_off_outlined,
        title: 'Group not found',
        subtitle: 'It may have been deleted or you may no longer be a member.',
        action: FilledButton(
          onPressed: () => context.go('/groups'),
          child: const Text('Back to Groups'),
        ),
      );
    }
    final me = Supa.currentUser?.id;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _GroupHeader(
          group: group,
          onEdit: group.isAdmin ? _editGroup : null,
          onChangeAvatar: group.isAdmin ? _changeAvatar : null,
          onOpenChat: group.conversationId == null
              ? null
              : () => context.push('/chat/${group.conversationId}'),
        ),
        if (group.isAdmin) ...[
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy ? null : _inviteMember,
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('Invite member'),
          ),
        ],
        if (group.isAdmin && _invites.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text('Pending invitations',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final invite in _invites)
            ListTile(
              key: ValueKey(invite.inviteId),
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(child: Icon(Icons.mail_outline)),
              title: Text(invite.inviteeName),
              subtitle: const Text('Invited'),
              trailing: TextButton(
                onPressed: _busy ? null : () => _revokeInvite(invite),
                child: const Text('Cancel invite'),
              ),
            ),
        ],
        const SizedBox(height: 20),
        Text('Members (${_members.length})',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        for (final entry in _members.asMap().entries)
          FadeSlideIn(
            key: ValueKey('member-${entry.value.userId}'),
            index: entry.key.clamp(0, 6),
            child: _MemberTile(
              member: entry.value,
              isMe: entry.value.userId == me,
              group: group,
              busy: _busy,
              onRemove: () => _removeMember(entry.value),
              onSetRole: (role) => _setRole(entry.value, role),
              onTransfer: () => _transferOwnership(entry.value),
            ),
          ),
        if (!embedded) const SizedBox(height: 24),
        if (embedded) const SizedBox(height: 24),
        if (group.isOwner)
          OutlinedButton.icon(
            onPressed: _busy ? null : _deleteGroup,
            style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete group'),
          )
        else
          OutlinedButton.icon(
            onPressed: _busy ? null : _leaveGroup,
            icon: const Icon(Icons.logout),
            label: const Text('Leave group'),
          ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.group,
    this.onEdit,
    this.onChangeAvatar,
    this.onOpenChat,
  });

  final ChatGroup group;
  final VoidCallback? onEdit;
  final VoidCallback? onChangeAvatar;
  final VoidCallback? onOpenChat;

  @override
  Widget build(BuildContext context) {
    final avatarUrl = Groups.avatarUrl(group.avatarPath);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(app_colors.componentRadius(context)),
        border: Border.all(
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
      child: Column(
        children: [
          Stack(
            children: [
              GestureDetector(
                onTap: onChangeAvatar,
                child: CircleAvatar(
                  radius: 44,
                  backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                  backgroundImage:
                      avatarUrl == null ? null : cachedImageProvider(avatarUrl),
                  child: avatarUrl == null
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
              if (onEdit != null) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Edit group',
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 20),
                ),
              ],
            ],
          ),
          if (group.description?.isNotEmpty == true) ...[
            const SizedBox(height: 4),
            Text(
              group.description!,
              style: BroComponents.secondary(Theme.of(context)),
              textAlign: TextAlign.center,
            ),
          ],
          const SizedBox(height: 8),
          Text(
            '${group.memberCount} ${group.memberCount == 1 ? 'member' : 'members'} · Private group',
            style: BroComponents.secondary(Theme.of(context), fontSize: 12),
          ),
          if (onOpenChat != null) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onOpenChat,
              icon: const Icon(Icons.chat_bubble_outline),
              label: const Text('Open group chat'),
            ),
          ],
        ],
      ),
    );
  }
}

class _MemberTile extends StatelessWidget {
  const _MemberTile({
    required this.member,
    required this.isMe,
    required this.group,
    required this.busy,
    required this.onRemove,
    required this.onSetRole,
    required this.onTransfer,
  });

  final ChatGroupMember member;
  final bool isMe;
  final ChatGroup group;
  final bool busy;
  final VoidCallback onRemove;
  final ValueChanged<String> onSetRole;
  final VoidCallback onTransfer;

  bool get _canRemove {
    if (isMe || member.isOwner) return false;
    if (group.isOwner) return true;
    return group.isAdmin && member.role == 'member';
  }

  @override
  Widget build(BuildContext context) {
    final avatarUrl = member.avatarUrl;
    final canManage = !isMe && !busy && group.isOwner && !member.isOwner;
    final items = <PopupMenuEntry<String>>[
      if (canManage && member.role == 'member')
        const PopupMenuItem(value: 'promote', child: Text('Make admin')),
      if (canManage && member.role == 'admin')
        const PopupMenuItem(value: 'demote', child: Text('Make member')),
      if (canManage)
        const PopupMenuItem(
          value: 'transfer',
          child: Text('Transfer ownership'),
        ),
      if (_canRemove)
        const PopupMenuItem(
          value: 'remove',
          child: Text('Remove from group'),
        ),
    ];
    return ListTile(
      key: ValueKey(member.userId),
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
        backgroundImage:
            avatarUrl == null ? null : cachedImageProvider(avatarUrl),
        child: avatarUrl == null
            ? Text(
                _initials(member.displayName),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              )
            : null,
      ),
      title: Row(
        children: [
          Flexible(
            child: Text(
              isMe ? '${member.displayName} (you)' : member.displayName,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          AnimatedSwitcher(
            duration: reduceMotionOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 150),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: animation.drive(Tween<double>(begin: 0.9, end: 1)),
                child: child,
              ),
            ),
            child: member.isOwner || member.role == 'admin'
                ? Row(
                    key: ValueKey(member.isOwner ? 'owner' : 'admin'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          member.isOwner ? 'Owner' : 'Admin',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onPrimaryContainer,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  )
                : const SizedBox.shrink(key: ValueKey('member')),
          ),
        ],
      ),
      subtitle: member.username.isEmpty
            ? null
            : Text(
                '@${member.username}',
                style: BroComponents.secondary(Theme.of(context), fontSize: 12),
              ),
      trailing: items.isEmpty
          ? null
          : PopupMenuButton<String>(
              enabled: !busy,
              onSelected: (value) {
                switch (value) {
                  case 'promote':
                    onSetRole('admin');
                  case 'demote':
                    onSetRole('member');
                  case 'transfer':
                    onTransfer();
                  case 'remove':
                    onRemove();
                }
              },
              itemBuilder: (_) => items,
            ),
    );
  }
}

class _UserPickerDialog extends StatefulWidget {
  const _UserPickerDialog();

  @override
  State<_UserPickerDialog> createState() => _UserPickerDialogState();
}

class _UserPickerDialogState extends State<_UserPickerDialog> {
  final _controller = TextEditingController();
  List<Profile> _results = [];
  bool _searching = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final term = _controller.text.trim();
    if (term.isEmpty) return;
    setState(() => _searching = true);
    try {
      final rows = await Supa.searchUsers(term, limit: 6);
      if (mounted) setState(() => _results = rows);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Search failed: ${friendlyErrorMessage(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Invite member'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Username or name',
                hintText: 'Search for a person',
              ),
              onSubmitted: (_) => _search(),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: _searching ? null : _search,
                icon: const Icon(Icons.search, size: 18),
                label: const Text('Search'),
              ),
            ),
            if (_searching)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: LinearProgressIndicator(),
              )
            else
              SizedBox(
                height: 220,
                child: ListView.builder(
                  itemCount: _results.length,
                  itemBuilder: (_, i) {
                    final profile = _results[i];
                    return ListTile(
                      key: ValueKey(profile.id),
                      leading: CircleAvatar(
                        backgroundColor: Theme.of(context)
                            .colorScheme
                            .primaryContainer,
                        child: Text(
                          _initials(profile.label),
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onPrimaryContainer,
                          ),
                        ),
                      ),
                      title: Text(profile.label),
                      onTap: () => Navigator.pop(context, profile),
                    );
                  },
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

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  if (parts.isEmpty || parts.first.isEmpty) return '?';
  if (parts.length == 1) {
    return parts.first
        .substring(0, parts.first.length.clamp(0, 2))
        .toUpperCase();
  }
  return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
}
