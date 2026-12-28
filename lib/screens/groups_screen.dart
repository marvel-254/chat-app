import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../models/group.dart';
import '../navigation/app_destinations.dart';
import '../services/groups.dart';
import '../theme/app_colors.dart' as app_colors;
import '../ui/errors.dart';
import '../ui/bro_components.dart';
import '../ui/motion.dart';
import '../ui/states.dart';
import '../widgets/hold_to_delete_button.dart';
import '../widgets/button_anchor_menu.dart';
import '../widgets/desktop_workspace_shell.dart';
import '../widgets/group_invite_tile.dart';
import '../ui/feature_nudge.dart';
import '../widgets/responsive_app_shell.dart';
import 'group_detail_screen.dart';
import '../widgets/cached_image.dart';

class GroupsScreen extends StatefulWidget {
  const GroupsScreen({super.key});

  @override
  State<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends State<GroupsScreen> {
  final _scrollController = ScrollController();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();

  StreamSubscription<List<ChatGroup>>? _groupsSub;
  StreamSubscription<List<GroupInvite>>? _invitesSub;

  bool _isLoading = true;
  String? _selectedGroupId;
  int _keyboardIndex = 0;
  final _groupListFocusNode = FocusNode(debugLabel: 'group-list');
  List<ChatGroup> _groups = [];
  List<GroupInvite> _invites = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadGroups();
    _invitesSub = Groups.watchPendingInvites().listen((invites) {
      if (!mounted) return;
      setState(() => _invites = invites);
    }, onError: (_) {
      // The initial fetch and fallback poll still cover temporary failures.
    });
    _groupsSub = Groups.watchMyGroups().listen((groups) {
      if (!mounted) return;
      setState(() {
        _groups = groups;
        _isLoading = false;
        if (_selectedGroupId != null &&
            !groups.any((group) => group.id == _selectedGroupId)) {
          _selectedGroupId = null;
        }
      });
    }, onError: (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    });
  }

  Future<void> _loadGroups() async {
    if (mounted) setState(() => _isLoading = true);
    try {
      final groups = await Groups.getAllGroups();
      if (!mounted) return;
      setState(() {
        _groups = groups;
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

  Future<void> _loadInvites() async {
    try {
      final invites = await Groups.pendingInvites();
      if (!mounted) return;
      setState(() => _invites = invites);
    } catch (_) {
      // Invitations are optional; the group list stays usable without them.
    }
  }

  Future<void> _respondToInvite(GroupInvite invite,
      {required bool accept}) async {
    try {
      if (accept) {
        await Groups.acceptInvite(invite.id);
      } else {
        await Groups.declineInvite(invite.id);
      }
      await Future.wait([_loadInvites(), _loadGroups()]);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                accept ? 'Joined ${invite.groupName}' : 'Invitation declined')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Could not respond: ${friendlyErrorMessage(e)}')),
      );
    }
  }

  Future<void> _createGroup() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a group name')),
      );
      return;
    }
    final description = _descriptionController.text.trim();
    await _createGroupNamed(name, description);
    if (!mounted) return;
    _nameController.clear();
    _descriptionController.clear();
  }

  /// Create a group with explicit name/description (used by the starter
  /// banner and the create dialog). Shows progress + errors inline.
  Future<void> _createGroupNamed(String name, String? description) async {
    try {
      await Groups.create(
        name: name,
        description: (description?.trim().isNotEmpty ?? false)
            ? description!.trim()
            : null,
      );
      if (!mounted) return;
      await _loadGroups();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$name group created')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content:
                Text('Could not create group: ${friendlyErrorMessage(e)}')),
      );
    }
  }

  Future<void> _deleteGroup(ChatGroup group) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Group'),
        content: Text(
            'Delete "${group.name}" and its conversation for everyone? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          HoldToDeleteButton(
            label: 'Delete',
            semanticsLabel: 'Hold to delete group',
            onConfirm: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await Groups.deleteGroup(group.id);
      if (!mounted) return;
      await _loadGroups();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Group deleted')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content:
                Text('Could not delete group: ${friendlyErrorMessage(e)}')),
      );
    }
  }

  void _showCreateGroupDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create Group'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _nameController,
                decoration: _groupField(
                  context,
                  label: 'Group Name *',
                  hint: 'e.g., Family, Weekend Crew',
                ),
                autofocus: true,
                maxLength: 100,
                textCapitalization: TextCapitalization.sentences,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _descriptionController,
                decoration: _groupField(
                  context,
                  label: 'Description',
                  hint: 'What is this group for?',
                ),
                maxLines: 3,
                maxLength: 500,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              _createGroup();
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  void _showEditGroupDialog(ChatGroup group) {
    final nameController = TextEditingController(text: group.name);
    final descriptionController =
        TextEditingController(text: group.description ?? '');
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit Group'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: _groupField(context, label: 'Group Name *'),
                maxLength: 100,
                textCapitalization: TextCapitalization.sentences,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: descriptionController,
                decoration: _groupField(context, label: 'Description'),
                maxLines: 3,
                maxLength: 500,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              nameController.dispose();
              descriptionController.dispose();
              Navigator.pop(context);
            },
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final name = nameController.text.trim();
              final description = descriptionController.text.trim();
              if (name.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Group name is required')),
                );
                return;
              }
              nameController.dispose();
              descriptionController.dispose();
              Navigator.pop(context);
              try {
                await Groups.updateGroup(
                  group.id,
                  name: name,
                  description: description,
                );
                await _loadGroups();
              } catch (e) {
                if (!mounted) return;
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                      content: Text(
                          'Could not update group: ${friendlyErrorMessage(e)}')),
                );
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _groupsSub?.cancel();
    _invitesSub?.cancel();
    _scrollController.dispose();
    _groupListFocusNode.dispose();
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, _) {
      final wide = MediaQuery.sizeOf(context).width >= app_colors.desktopWideBreakpoint;
      final createAction = IconButton(
        tooltip: 'Create group',
        icon: const Icon(Icons.add),
        onPressed: _showCreateGroupDialog,
      );
      if (wide) {
        return DesktopWorkspaceShell(
          navIndex: AppNav.groups,
          listTitle: 'Groups',
          listActions: [createAction],
          detailTitle: _selectedGroupId == null ? 'No group selected' : null,
          detailSubtitle: 'Pick a group from the list to see its members',
          detailPane: _selectedGroupId == null
              ? Center(
                  child: Icon(Icons.groups_outlined,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      size: 56))
              : GroupDetailScreen(
                  key: ValueKey(_selectedGroupId),
                  groupId: _selectedGroupId!,
                  embedded: true,
                ),
          listPane: Focus(
            focusNode: _groupListFocusNode,
            onKeyEvent: (node, event) => _onListKeyEvent(event, wide: wide),
            child: _buildListBody(wide: true),
          ),
        );
      }
      return ResponsiveAppShell(
        title: 'Groups',
        subtitle: 'Private spaces for the people you choose',
        navIndex: AppNav.groups,
        actions: [createAction],
        body: Focus(
          focusNode: _groupListFocusNode,
          onKeyEvent: (node, event) => _onListKeyEvent(event, wide: wide),
          child: _buildListBody(wide: false),
        ),
      );
    });
  }

  void _openGroup(ChatGroup group, int index, bool wide) {
    setState(() => _keyboardIndex = index);
    if (wide) {
      setState(() => _selectedGroupId = group.id);
      return;
    }
    context.push('/groups/${group.id}');
  }

  KeyEventResult _onListKeyEvent(KeyEvent event, {required bool wide}) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (_groups.isEmpty) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
        event.logicalKey == LogicalKeyboardKey.arrowUp) {
      final step = event.logicalKey == LogicalKeyboardKey.arrowDown ? 1 : -1;
      setState(() {
        _keyboardIndex = (_keyboardIndex + step).clamp(0, _groups.length - 1);
      });
      _scrollController.animateTo(
        (_keyboardIndex * 108)
            .clamp(0.0, _scrollController.position.maxScrollExtent)
            .toDouble(),
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
      );
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      _openGroup(
        _groups[_keyboardIndex.clamp(0, _groups.length - 1)],
        _keyboardIndex,
        wide,
      );
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _buildListBody({required bool wide}) {
    return CustomScrollView(
      controller: _scrollController,
      physics: elasticScrollPhysics(context),
      slivers: [
        if (_invites.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius:
                      BorderRadius.circular(app_colors.componentRadius(context)),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Invitations (${_invites.length})',
                        style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 8),
                    for (final invite in _invites)
                      GroupInviteTile(
                        invite: invite,
                        onAccept: () => _respondToInvite(invite, accept: true),
                        onDecline: () =>
                            _respondToInvite(invite, accept: false),
                      ),
                  ],
                ),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: _isLoading
              ? const AppLoader()
              : _error != null
                  ? AppErrorState(
                      title: "We couldn't load your groups",
                      detail: friendlyErrorMessage(_error,
                          fallback: kLoadFailedDetail),
                      onRetry: _loadGroups,
                    )
                  : _groups.isEmpty
                      ? Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                              child: StarterGroupBanner(
                                onCreateGroup: _createGroupNamed,
                              ),
                            ),
                            AppEmptyState(
                              icon: Icons.groups_rounded,
                              title: 'No groups yet',
                              subtitle:
                                  'Create a private group and invite the people you want in it',
                              action: FilledButton(
                                onPressed: _showCreateGroupDialog,
                                child: const Text('Create group'),
                              ),
                            ),
                          ],
                        )
                      : Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Your Groups (${_groups.length})',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 12),
                              ReorderableListView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: _groups.length,
                                buildDefaultDragHandles:
                                    reduceMotionOf(context),
                                onReorderItem: (oldIndex, newIndex) {
                                  setState(() {
                                    final group = _groups.removeAt(oldIndex);
                                    _groups.insert(newIndex, group);
                                  });
                                },
                                proxyDecorator: (child, index, animation) {
                                  return AnimatedBuilder(
                                    animation: animation,
                                    builder: (context, child) {
                                      final t = Curves.elasticOut
                                          .transform(animation.value);
                                      final scale = reduceMotionOf(context)
                                          ? 1.0
                                          : 1.0 + 0.08 * (1 - t);
                                      return Opacity(
                                        opacity: reduceMotionOf(context)
                                            ? 1.0
                                            : 1.0 -
                                                0.15 * (1 - animation.value),
                                        child: Transform.scale(
                                          scale: scale,
                                          child: Material(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .surface,
                                            elevation: 12,
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            child: child,
                                          ),
                                        ),
                                      );
                                    },
                                    child: child,
                                  );
                                },
                                itemBuilder: (context, index) {
                                  final group = _groups[index];
                                  return ReorderableDelayedDragStartListener(
                                    key: ValueKey(group.id),
                                    index: index,
                                    child: FadeSlideIn(
                                      index: index.clamp(0, 8),
                                      child: PressScale(
                                        scaleFactor: 0.98,
                                        child: _GroupCard(
                                          group: group,
                                          onEdit: group.isAdmin
                                              ? () =>
                                                  _showEditGroupDialog(group)
                                              : null,
                                          onDelete: group.isOwner
                                              ? () => _deleteGroup(group)
                                              : null,
                                          onTap: () =>
                                              _openGroup(group, index, wide),
                                          selected:
                                              _selectedGroupId == group.id,
                                          highlighted: _keyboardIndex == index,
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
        ),
      ],
    );
  }
}

/// Outlined text field with consistent padding and the app's corner radius.
InputDecoration _groupField(
  BuildContext context, {
  required String label,
  String? hint,
}) {
  final radius = app_colors.componentRadius(context);
  final scheme = Theme.of(context).colorScheme;
  return InputDecoration(
    labelText: label,
    hintText: hint,
    filled: true,
    fillColor: scheme.surfaceContainerHighest,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide.none,
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(color: scheme.outlineVariant),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(color: scheme.primary, width: 1.5),
    ),
  );
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({
    required this.group,
    this.onTap,
    this.onEdit,
    this.onDelete,
    this.selected = false,
    this.highlighted = false,
  });

  final ChatGroup group;
  final VoidCallback? onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final bool selected;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final avatarUrl = Groups.avatarUrl(group.avatarPath);
    return InkWell(
      onTap: onTap,
      hoverColor: Theme.of(context)
          .colorScheme
          .surfaceContainerHighest
          .withValues(alpha: 0.6),
      focusColor: Theme.of(context)
          .colorScheme
          .surfaceContainerHighest
          .withValues(alpha: 0.6),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius:
              BorderRadius.circular(app_colors.componentRadius(context)),
          border: Border.all(
            color: selected || highlighted
                ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.7)
                : Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .primary
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: avatarUrl == null
                  ? Center(
                      child: Text(
                        _initials(group.name),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    )
                  : CachedImage(
                      url: avatarUrl,
                      fit: BoxFit.cover,
                      memCacheWidth: 120,
                      errorWidget: Center(
                        child: Text(
                          _initials(group.name),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group.name,
                    style: BroComponents.primary(Theme.of(context),
                        fontSize: 16),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (group.description?.isNotEmpty == true)
                    Text(
                      group.description!,
                      style: BroComponents.secondary(Theme.of(context),
                          fontSize: 13),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.people_alt_outlined,
                          size: 13,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant),
                      const SizedBox(width: 4),
                      Text(
                        '${group.memberCount} ${group.memberCount == 1 ? 'member' : 'members'}',
                        style: BroComponents.secondary(Theme.of(context),
                            fontSize: 12),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          group.isOwner
                              ? 'Owner'
                              : group.isAdmin
                                  ? 'Admin'
                                  : 'Member',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (onEdit != null || onDelete != null)
              ButtonAnchorMenu<String>(
                tooltip: 'Group options',
                items: [
                  if (onEdit != null)
                    AnchoredMenuItem<String>(
                      value: 'edit',
                      label: 'Edit',
                      icon: Icons.edit_outlined,
                    ),
                  if (onDelete != null)
                    AnchoredMenuItem<String>(
                      value: 'delete',
                      label: 'Delete',
                      icon: Icons.delete_outline,
                      destructive: true,
                    ),
                ],
                onSelected: (value) {
                  if (value == 'edit') onEdit?.call();
                  if (value == 'delete') onDelete?.call();
                },
              ),
          ],
        ),
      ),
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
