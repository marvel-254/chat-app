import 'dart:async';

import 'package:flutter/material.dart';

import '../navigation/app_destinations.dart';
import 'package:flutter/services.dart';
import '../ui/states.dart';
import '../ui/errors.dart';
import '../ui/motion.dart';
import '../ui/feature_nudge.dart';
import '../models/circle.dart';
import '../services/circles.dart';
import '../theme/app_colors.dart' as app_colors;
import '../widgets/circle_invite_tile.dart';
import '../widgets/responsive_app_shell.dart';
import '../widgets/desktop_workspace_shell.dart';
import '../services/onboarding_flags.dart';
import 'circle_detail_screen.dart';

class _DraggableCircleCard extends StatelessWidget {
  final Circle circle;
  final int index;
  final bool isDragging;
  final VoidCallback? onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const _DraggableCircleCard({
    required this.circle,
    required this.index,
    required this.isDragging,
    this.onTap,
    this.onEdit,
    this.onDelete,
    this.selected = false,
    this.highlighted = false,
  });

  final bool selected;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final card = PressScale(
      scaleFactor: 0.98,
      child: _CirclesCard(
        circle: circle,
        onEdit: onEdit,
        onDelete: onDelete,
        onTap: onTap,
        selected: selected,
        highlighted: highlighted,
      ),
    );

    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
      return card;
    }

    return AnimatedSlideItem(
      index: index,
      child: card,
    );
  }
}

class CirclesScreen extends StatefulWidget {
  const CirclesScreen({super.key});

  @override
  State<CirclesScreen> createState() => _CirclesScreenState();
}

class _CirclesScreenState extends State<CirclesScreen> with NudgeHostMixin {
  final _scrollController = ScrollController();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _addMemberController = TextEditingController();

  StreamSubscription<List<Circle>>? _circlesSub;
  StreamSubscription<List<CircleInvite>>? _invitesSub;

  bool _isLoading = true;
  String? _selectedCircleId;
  int _keyboardIndex = 0;
  final _circleListFocusNode = FocusNode(debugLabel: 'circle-list');
  List<Circle> _circles = [];
  List<CircleInvite> _invites = [];
  String? _error;
  bool _circlesNudgeSeen = false;

  @override
  void initState() {
    super.initState();
    _loadCircles();
    _checkCirclesNudge();
    _invitesSub = Circles.watchPendingInvites().listen((invites) {
      if (!mounted) return;
      setState(() => _invites = invites);
    }, onError: (_) {
      // The initial fetch and the 60s fallback still cover temporary failures.
    });
    _circlesSub = Circles.watchMyCircles().listen((circles) {
      if (!mounted) return;
      setState(() {
        _circles = circles;
        _isLoading = false;
      });
    }, onError: (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    });
  }

  Future<void> _checkCirclesNudge() async {
    _circlesNudgeSeen = await OnboardingFlags.hasSeenCirclesNudge();
    if (!_circlesNudgeSeen) {
      showNudge();
    }
  }

  Future<void> _loadCircles() async {
    setState(() => _isLoading = true);
    try {
      final circles = await Circles.getAllCircles();
      if (!mounted) return;
      setState(() {
        _circles = circles;
        _isLoading = false;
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
      final invites = await Circles.pendingInvites();
      if (!mounted) return;
      setState(() => _invites = invites);
    } catch (_) {
      // Invitations are optional; the circle list stays usable without them.
    }
  }

  Future<void> _respondToInvite(CircleInvite invite, {required bool accept}) async {
    try {
      if (accept) {
        await Circles.acceptInvite(invite.id);
      } else {
        await Circles.declineInvite(invite.id);
      }
      await Future.wait([_loadInvites(), _loadCircles()]);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(accept ? 'Joined ${invite.circleName}' : 'Invitation declined')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not respond: ${friendlyErrorMessage(e)}')),
      );
    }
  }

  Future<void> _createCircle() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a circle name')),
      );
      return;
    }

    try {
      final circleId = await Circles.create(
        name: name,
        description: _descriptionController.text.trim().isEmpty
            ? null
            : _descriptionController.text.trim(),
      );

      await Circles.join(circleId);

      await Circles.linkConversation(circleId, circleId);

      setState(() {
        _nameController.clear();
        _descriptionController.clear();
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Circle created!')),
      );
    } catch (e) {
      setState(() => _error = e.toString());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to create circle: $e')),
      );
    }
  }

  Future<void> _deleteCircle(String circleId, String circleName) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Circle'),
        content: Text('Are you sure you want to delete "$circleName"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: Colors.red,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await Circles.deleteCircle(circleId);
        setState(() {
          _circles.removeWhere((c) => c.id == circleId);
        });
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Circle deleted')),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete circle: $e')),
        );
      }
    }
  }

  void _showCreateCircleDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create New Circle'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Circle Name *',
                  hintText: 'e.g., Work Friends, Gaming Squad',
                  border: OutlineInputBorder(),
                ),
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _descriptionController,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  hintText: 'What is this circle about?',
                  border: OutlineInputBorder(),
                ),
                maxLines: 3,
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
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);
              await _createCircle();
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _circlesSub?.cancel();
    _invitesSub?.cancel();
    _scrollController.dispose();
    _circleListFocusNode.dispose();
    _nameController.dispose();
    _descriptionController.dispose();
    _addMemberController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= app_colors.desktopWideBreakpoint;
      final createAction = IconButton(
        tooltip: 'Create circle',
        icon: const Icon(Icons.add),
        onPressed: _showCreateCircleDialog,
      );
      if (wide) {
        return DesktopWorkspaceShell(
          navIndex: AppNav.circles,
          listTitle: 'Circles',
          listActions: [createAction],
          detailTitle: _selectedCircleId == null
              ? 'No circle selected'
              : null,
          detailSubtitle: 'Pick a circle from the list to see its members',
          detailPane: _selectedCircleId == null
              ? const Center(
                  child: Icon(Icons.groups_outlined,
                      color: app_colors.P.muted, size: 56))
              : CircleDetailScreen(
                  circleId: _selectedCircleId!,
                  embedded: true,
                ),
          listPane: Focus(
            focusNode: _circleListFocusNode,
            onKeyEvent: (node, event) =>
                _onListKeyEvent(event, wide: wide),
            child: _buildListBody(wide: true),
          ),
        );
      }
      return ResponsiveAppShell(
        title: 'Circles',
        subtitle: 'Small groups for the people who matter',
        navIndex: AppNav.circles,
        actions: [createAction],
        body: Focus(
          focusNode: _circleListFocusNode,
          onKeyEvent: (node, event) => _onListKeyEvent(event, wide: wide),
          child: _buildListBody(wide: false),
        ),
      );
    });
  }

  void _openCircle(Circle circle, int index, bool wide) {
    setState(() => _keyboardIndex = index);
    if (wide) {
      setState(() => _selectedCircleId = circle.id);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CircleDetailScreen(circleId: circle.id),
      ),
    );
  }

  KeyEventResult _onListKeyEvent(KeyEvent event, {required bool wide}) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (_circles.isEmpty) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
        event.logicalKey == LogicalKeyboardKey.arrowUp) {
      final step = event.logicalKey == LogicalKeyboardKey.arrowDown ? 1 : -1;
      setState(() {
        _keyboardIndex =
            (_keyboardIndex + step).clamp(0, _circles.length - 1);
      });
      _scrollController.animateTo(
        (_keyboardIndex * 108).clamp(
          0.0,
          _scrollController.position.maxScrollExtent,
        ).toDouble(),
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
      );
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      _openCircle(
        _circles[_keyboardIndex.clamp(0, _circles.length - 1)],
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
        slivers: [
          if (_invites.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: app_colors.P.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: app_colors.P.border.withValues(alpha: 0.4)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Invitations (${_invites.length})',
                          style: Theme.of(context).textTheme.titleSmall),
                      const SizedBox(height: 8),
                      for (final invite in _invites)
                        CircleInviteTile(
                          invite: invite,
                          onAccept: () =>
                              _respondToInvite(invite, accept: true),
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
                        title: "We couldn't load your circles",
                        detail: friendlyErrorMessage(_error,
                            fallback: kLoadFailedDetail),
                        onRetry: _loadCircles,
                      )
                    : _circles.isEmpty
                        ? AppEmptyState(
                            icon: Icons.groups_rounded,
                            title: 'No circles yet',
                            subtitle: 'Create your first circle to get started',
                            action: FilledButton(
                              onPressed: _showCreateCircleDialog,
                              child: const Text('Create circle'),
                            ),
                          )
                    : Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                maybeBuildNudge(
                                  icon: Icons.groups_rounded,
                                  title: 'Welcome to Circles',
                                  message:
                                      'Create small groups for the people who matter most. Drag to reorder, long-press for options.',
                                  markSeen: OnboardingFlags.markCirclesNudgeSeen,
                                  actionLabel: 'Create your first circle',
                                  onAction: _showCreateCircleDialog,
                                ),
                                Text(
                                  'Your Circles (${_circles.length})',
                                  style:
                                      Theme.of(context).textTheme.titleMedium,
                                ),
                                const SizedBox(height: 12),
                                ReorderableListView.builder(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemCount: _circles.length,
<<<<<<< HEAD
                                  proxyDecorator: (child, index, animation) {
                                    final t = Curves.easeOut.transform(animation.value);
                                    final scale = 1.0 + (0.08 * t);
                                    final elevation = 8.0 * t;
                                    if (reduceMotionOf(context)) {
                                      return child;
                                    }
                                    return AnimatedBuilder(
                                      animation: animation,
                                      builder: (context, child) {
                                        return Transform.scale(
                                          scale: scale,
                                          child: Material(
                                            elevation: elevation,
                                            borderRadius: BorderRadius.circular(12),
                                            color: app_colors.P.surface,
                                            child: child,
=======
                                  buildDefaultDragHandles:
                                      reduceMotionOf(context),
                                  onReorder: (oldIndex, newIndex) {
                                    setState(() {
                                      if (newIndex > oldIndex) newIndex--;
                                      final circle =
                                          _circles.removeAt(oldIndex);
                                      _circles.insert(newIndex, circle);
                                    });
                                  },
                                  onReorderItem: (oldIndex, newIndex) {
                                    setState(() {
                                      if (newIndex > oldIndex) newIndex--;
                                      final circle =
                                          _circles.removeAt(oldIndex);
                                      _circles.insert(newIndex, circle);
                                    });
                                  },
                                  proxyDecorator: (child, index, animation) {
                                    return AnimatedBuilder(
                                      animation: animation,
                                      builder: (context, child) {
                                        final t =
                                            Curves.elasticOut
                                                .transform(animation.value);
                                        final scale =
                                            reduceMotionOf(context)
                                                ? 1.0
                                                : 1.0 + 0.08 * (1 - t);
                                        return Opacity(
                                          opacity: reduceMotionOf(context)
                                              ? 1.0
                                              : 1.0 - 0.15 * (1 - animation.value),
                                          child: Transform.scale(
                                            scale: scale,
                                            child: Material(
                                              color: app_colors.P.surface,
                                              elevation: 12,
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              child: child,
                                            ),
>>>>>>> 559ce47 (feat: circle drag reorder with spring preview)
                                          ),
                                        );
                                      },
                                      child: child,
                                    );
                                  },
<<<<<<< HEAD
                                  onReorderItem: (oldIndex, newIndex) {
                                    setState(() {
                                      final item = _circles.removeAt(oldIndex);
                                      _circles.insert(newIndex, item);
                                    });
                                  },
                                  itemBuilder: (context, index) {
                                    final circle = _circles[index];
                                    return KeyedSubtree(
                                      key: ValueKey(circle.id),
                                      child: _DraggableCircleCard(
                                        circle: circle,
                                        index: index,
                                        isDragging: false,
                                        onEdit: () => _showEditCircleDialog(circle),
                                        onDelete: () => _deleteCircle(circle.id, circle.name),
                                        onTap: () => _openCircle(circle, index, wide),
                                        selected: _selectedCircleId == circle.id,
                                        highlighted: _keyboardIndex == index,
=======
                                  itemBuilder: (context, index) {
                                    final circle = _circles[index];
                                    return ReorderableDelayedDragStartListener(
                                      key: ValueKey(circle.id),
                                      index: index,
                                      child: FadeSlideIn(
                                        index: index.clamp(0, 8),
                                        child: PressScale(
                                          scaleFactor: 0.98,
                                          child: _CirclesCard(
                                            circle: circle,
                                            onEdit: () =>
                                                _showEditCircleDialog(circle),
                                            onDelete: () => _deleteCircle(
                                                circle.id, circle.name),
                                            onTap: () =>
                                                _openCircle(circle, index, wide),
                                            selected:
                                                _selectedCircleId == circle.id,
                                            highlighted:
                                                _keyboardIndex == index,
                                          ),
                                        ),
>>>>>>> 559ce47 (feat: circle drag reorder with spring preview)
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

  void _showEditCircleDialog(Circle circle) {
    final nameController = TextEditingController(text: circle.name);
    final descriptionController =
        TextEditingController(text: circle.description ?? '');
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit Circle'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: const InputDecoration(
                  labelText: 'Circle Name *',
                  border: OutlineInputBorder(),
                ),
                textCapitalization: TextCapitalization.sentences,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: descriptionController,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  border: OutlineInputBorder(),
                ),
                maxLines: 3,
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
          ElevatedButton(
            onPressed: () async {
              final name = nameController.text.trim();
              final description = descriptionController.text.trim();
              nameController.dispose();
              descriptionController.dispose();
              Navigator.pop(context);
              if (name.isEmpty) return;
              await Circles.updateCircle(
                circle.id,
                name: name,
                description: description.isEmpty ? null : description,
              );
              await _loadCircles();
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

class _CirclesCard extends StatelessWidget {
  final Circle circle;
  final VoidCallback? onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const _CirclesCard({
    required this.circle,
    this.onTap,
    this.onEdit,
    this.onDelete,
    this.selected = false,
    this.highlighted = false,
  });

  final bool selected;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      hoverColor: app_colors.P.surfaceHigh.withValues(alpha: 0.6),
      focusColor: app_colors.P.surfaceHigh.withValues(alpha: 0.6),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: app_colors.P.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected || highlighted
                ? app_colors.P.primary.withValues(alpha: 0.7)
                : app_colors.P.border.withValues(alpha: 0.4),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: app_colors.P.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: Text(
                  getInitials(circle.name),
                  style: const TextStyle(
                    color: app_colors.P.primary,
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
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
                    circle.name,
                    style: const TextStyle(
                      color: app_colors.P.text,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (circle.description?.isNotEmpty == true)
                    Text(
                      circle.description ?? '',
                      style: const TextStyle(
                          color: app_colors.P.muted, fontSize: 13),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(Icons.people,
                          size: 12, color: app_colors.P.muted),
                      const SizedBox(width: 4),
                      Text(
                        '${circle.memberCount} members',
                        style: const TextStyle(
                            color: app_colors.P.muted, fontSize: 12),
                      ),
                      const SizedBox(width: 8),
                      if (circle.isMember == false)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: app_colors.P.primary.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'Not a member',
                            style: TextStyle(
                              color: app_colors.P.primary,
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
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              onSelected: (value) {
                if (value == 'edit') onEdit?.call();
                if (value == 'delete') onDelete?.call();
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String getInitials(String name) {
    final parts = name.trim().split(' ');
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first.substring(0, parts.first.length.clamp(0, 2)).toUpperCase();
    }
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }
}
