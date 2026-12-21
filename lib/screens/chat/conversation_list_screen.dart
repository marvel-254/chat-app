import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../ui/errors.dart';
import '../../services/search_safety.dart';
import '../../services/supabase.dart';
import '../../services/connection_monitor.dart';
import '../../services/groups.dart';
import '../../services/people_search_history.dart';
import '../../services/presence.dart';
import '../../models/profile.dart';
import '../../ui/states.dart';
import '../../theme/app_colors.dart' as app_colors;
import 'widgets/avatar.dart';
import '../../widgets/status_ring_avatar.dart';
import '../../widgets/responsive_app_shell.dart';
import '../../widgets/desktop_workspace_shell.dart';
import '../../widgets/recent_people_searches.dart';
import '../../services/push_notifications.dart';
import '../../ui/motion.dart';
import '../../widgets/search_highlight.dart';
import '../../widgets/feature_nudge.dart';
import '../../services/notification_channels.dart';
import '../../services/chat_list_state.dart';

class _ErrorState extends StatelessWidget {
  const _ErrorState(
      {required this.message, this.detail, required this.onRetry});
  final String message;
  final String? detail;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_outlined,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                size: 48),
            SizedBox(height: 12),
            Text(message,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 16,
                    fontWeight: FontWeight.w600)),
            if (detail != null) ...[
              SizedBox(height: 6),
              Text(detail!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 13,
                      height: 1.4)),
            ],
            SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: Icon(Icons.refresh),
              label: Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatConversationTimestamp(DateTime dt) {
  final now = DateTime.now();
  final local = dt.toLocal();
  if (now.year == local.year) {
    return DateFormat('MMM d').format(local);
  }
  return DateFormat('MM/dd/yy').format(local);
}

Future<void> _signOutFromShell(BuildContext context) async {
  await PushNotifications.unregisterCurrentToken();
  await Supa.signOut();
  if (context.mounted) context.go('/login');
}

/// Standalone Chats route. On wide desktop it hosts the three-pane workspace;
/// below 1200 px it keeps the existing single-pane responsive layout.
class ConversationListScreen extends StatelessWidget {
  const ConversationListScreen({super.key});

  static final GlobalKey<ConversationListPaneState> paneKey =
      GlobalKey<ConversationListPaneState>();

  @override
  Widget build(BuildContext context) {
    final actions = <Widget>[
      IconButton(
        icon: Icon(Icons.settings_outlined),
        tooltip: 'Settings',
        onPressed: () => context.push('/settings'),
      ),
      IconButton(
        icon: Icon(Icons.logout),
        tooltip: 'Sign out',
        onPressed: () => _signOutFromShell(context),
      ),
    ];
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth >= app_colors.desktopWideBreakpoint) {
        return DesktopWorkspaceShell(
          navIndex: 0,
          listTitle: 'Chats',
          listActions: actions,
          detailTitle: 'No conversation selected',
          detailSubtitle: 'Pick a chat from the list, or start a new one below',
          detailPane: const _DetailEmptyState(),
          listPane: ConversationListPane(
            key: paneKey,
            embedded: true,
            onConversationSelected: (conv) =>
                context.go('/chat/${conv.id}', extra: conv.toPeerProfile()),
          ),
        );
      }
      return ResponsiveAppShell(
        title: 'Chats',
        subtitle: 'Your conversations and new contacts',
        navIndex: 0,
        body: ConversationListPane(key: paneKey),
        actions: actions,
        floatingActionButton: FloatingActionButton(
          backgroundColor: Theme.of(context).colorScheme.primary,
          foregroundColor: Theme.of(context).colorScheme.onPrimary,
          tooltip: 'New message',
          elevation: 4,
          // "New message" now opens the discovery flow so it matches its
          // label. Search remains one tap away via the visible search field
          // and the "/" shortcut, so we intentionally no longer call
          // focusSearch() here.
          onPressed: () => context.push('/suggest-friends'),
          child: Icon(Icons.edit_outlined, size: 22),
        ),
      );
    });
  }
}

/// The reusable chat list. It is used both as the standalone Chats page and as
/// the middle pane of the wide desktop workspace.
class ConversationListPane extends StatefulWidget {
  const ConversationListPane({
    super.key,
    this.embedded = false,
    this.selectedId,
    this.onConversationSelected,
  });

  final bool embedded;
  final String? selectedId;
  final void Function(Conversation conversation)? onConversationSelected;

  @override
  ConversationListPaneState createState() => ConversationListPaneState();
}

class _MessageRequestTile extends StatelessWidget {
  const _MessageRequestTile({
    required this.request,
    required this.onAccept,
    required this.onDecline,
    required this.onOpen,
  });

  final Map<String, dynamic> request;
  final Future<void> Function() onAccept;
  final Future<void> Function() onDecline;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final name = (request['peer_display_name'] as String?)?.trim();
    final username = (request['peer_username'] as String?)?.trim();
    final label = name?.isNotEmpty == true
        ? name!
        : (username?.isNotEmpty == true ? '@$username' : 'New contact');
    final avatarUrl = request['peer_avatar_url'] as String?;
    final initial = label.replaceFirst('@', '').trim();
    return ListTile(
      onTap: onOpen,
      leading: Avatar(
        name: initial.isEmpty ? '?' : initial[0].toUpperCase(),
        url: avatarUrl,
        size: 42,
      ),
      title: Text(label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w600)),
      subtitle: Text(
        (request['last_message'] as String?)?.trim().isNotEmpty == true
            ? request['last_message'] as String
            : 'Wants to start a conversation',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 12),
      ),
      trailing: Wrap(
        spacing: 2,
        children: [
          IconButton(
            tooltip: 'Decline',
            onPressed: () => onDecline(),
            icon: Icon(Icons.close,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                size: 20),
          ),
          IconButton(
            tooltip: 'Accept',
            onPressed: () => onAccept(),
            icon: Icon(Icons.check_circle_outline,
                color: Theme.of(context).colorScheme.primary, size: 22),
          ),
        ],
      ),
    );
  }
}

class ConversationListPaneState extends State<ConversationListPane> {
  final _search = TextEditingController();
  final _searchFocusNode = FocusNode();
  final _listFocusNode = FocusNode(debugLabel: 'conversation-list');
  final _listScrollController = ScrollController();
  final _refreshKey = GlobalKey<RefreshIndicatorState>();
  List<Conversation> _visibleConversations = <Conversation>[];
  int _keyboardIndex = 0;
  late Stream<List<Conversation>> _conversations = Supa.watchConversations();
  StreamSubscription<List<StatusPost>>? _statusSub;
  Set<String> _statusUserIds = {};

  // Multi-select mode (WhatsApp-style long-press actions).
  final Set<String> _selectedConversationIds = <String>{};
  final Set<String> _markedUnreadIds = <String>{};
  bool _showArchived = false;
  bool get _selectionMode => _selectedConversationIds.isNotEmpty;

  Future<List<FriendSuggestion>>? _suggestions;
  List<Profile> _searchResults = [];
  List<Map<String, dynamic>> _messageSearchResults = [];
  List<Conversation> _allConversations = [];
  Timer? _searchDebounce;
  int _searchRequestId = 0;
  bool _searchLoading = false;
  bool _searchCompleted = false;
  String? _searchError;
  void _onConnectivityChanged() {
    if (!mounted || !ConnectionMonitor.isOnline.value) return;
    Supa.triggerConversationRefresh();
  }

  @override
  void initState() {
    super.initState();
    ConnectionMonitor.isOnline.addListener(_onConnectivityChanged);
    _searchFocusNode.addListener(_onSearchFocusChanged);
    _suggestions = Supa.getFriendSuggestions(limit: 8).catchError((e) {
      debugPrint('Failed to load chat suggestions: $e');
      return <FriendSuggestion>[];
    });
    _statusSub = Supa.watchStatuses().listen((posts) {
      if (!mounted) return;
      setState(() => _statusUserIds = {for (final p in posts) p.userId});
    }, onError: (_) {});
    unawaited(ChatListState.loadMarkedUnread(Supa.currentUser?.id).then((ids) {
      if (mounted) setState(() => _markedUnreadIds.addAll(ids));
    }));
  }

  void _reloadSuggestions() {
    if (mounted) {
      setState(() => _suggestions = Supa.getFriendSuggestions(limit: 8));
    }
  }

  void _onSearchChanged(String value, {bool immediate = false}) {
    _searchDebounce?.cancel();
    final requestId = ++_searchRequestId;
    final query = value.trim();
    setState(() {
      _searchResults = [];
      _messageSearchResults = [];
      _searchError = null;
      _searchLoading = false;
      _searchCompleted = false;
    });
    if (query.isEmpty) return;

    final delay = immediate ? Duration.zero : const Duration(milliseconds: 300);
    _searchDebounce = Timer(delay, () async {
      if (!mounted || requestId != _searchRequestId) return;
      setState(() => _searchLoading = true);
      List<Profile> people = [];
      List<Map<String, dynamic>> messages = [];
      var peopleFailed = false;
      try {
        people = await Supa.searchUsers(query);
      } catch (e) {
        peopleFailed = true;
        debugPrint('People search failed: $e');
      }
      try {
        messages = await Supa.searchAllMessages(query: query);
      } catch (e) {
        // The RPC may not be deployed yet; people search still works.
        debugPrint('Message search failed: $e');
      }
      if (!mounted || requestId != _searchRequestId) return;
      setState(() {
        _searchResults = people;
        _messageSearchResults = messages;
        _searchError =
            peopleFailed && messages.isEmpty ? kLoadFailedDetail : null;
        _searchLoading = false;
        _searchCompleted = true;
      });
    });
  }

  @override
  void dispose() {
    ConnectionMonitor.isOnline.removeListener(_onConnectivityChanged);
    _searchRequestId++;
    _statusSub?.cancel();
    _searchDebounce?.cancel();
    _search.dispose();
    _searchFocusNode.removeListener(_onSearchFocusChanged);
    _listFocusNode.dispose();
    _listScrollController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  String? _searchAccountId() => Supa.currentUser?.id;

  void _onSearchFocusChanged() => setState(() {});

  void _rememberSearch(String value) {
    unawaited(PeopleSearchHistory.remember(_searchAccountId(), value));
  }

  void _selectRecentSearch(String value) {
    _search.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    _searchFocusNode.requestFocus();
    _rememberSearch(value);
    _onSearchChanged(value, immediate: true);
  }

  void _clearSearch() {
    _search.clear();
    _onSearchChanged('');
    _searchFocusNode.requestFocus();
  }

  void _onSearchResultTap(Profile user) {
    _rememberSearch(_search.text);
    FocusScope.of(context).unfocus();
    _startDM(user.id);
  }

  Future<void> _startDM(String peerId) async {
    try {
      final conv = await Supa.getOrCreateDM(peerId);
      if (mounted) context.go('/chat/${conv.id}');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text("We couldn't open that chat. Please try again.")),
      );
    }
  }

  Widget _conversationAvatar(BuildContext context, Conversation conv) {
    if (conv.isGroup) {
      return Avatar(
        name: conv.peerInitial,
        url: Groups.avatarUrl(conv.groupAvatarPath),
        size: 46,
      );
    }
    final hasStatus =
        conv.peerId != null && _statusUserIds.contains(conv.peerId);
    // Subscribe to this peer's online state only, not the global presence
    // epoch: a refresh for any other peer must not rebuild this row.
    final avatar = ValueListenableBuilder<bool>(
      valueListenable: Presence.watchOnline(conv.peerId),
      builder: (_, online, ___) => Avatar(
        name: conv.peerInitial,
        url: conv.peerAvatarUrl,
        size: 46,
        showOnlineDot: online,
      ),
    );
    if (hasStatus) {
      return StatusRingAvatar(
        size: 46,
        onTap: _selectionMode
            ? null
            : () => context.push('/status/view/${conv.peerId}'),
        child: avatar,
      );
    }
    return GestureDetector(
      onTap: !_selectionMode && conv.peerId != null
          ? () => context.push('/profile/${conv.peerId}')
          : null,
      child: avatar,
    );
  }

  Widget _messageRequestsSection(BuildContext context) {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: Supa.watchMessageRequests(),
      builder: (context, snapshot) {
        final requests = snapshot.data ?? const <Map<String, dynamic>>[];
        if (requests.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius:
                  BorderRadius.circular(app_colors.componentRadius(context)),
              border: Border.all(
                  color: Theme.of(context)
                      .colorScheme
                      .primary
                      .withValues(alpha: 0.28)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(14, 12, 14, 4),
                  child: Text('Message requests',
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontWeight: FontWeight.w700,
                          fontSize: 14)),
                ),
                for (final request in requests.take(5))
                  _MessageRequestTile(
                    request: request,
                    onAccept: () async {
                      final conversationId =
                          request['conversation_id'] as String?;
                      final peerId = request['peer_id'] as String?;
                      if (conversationId == null || peerId == null) return;
                      await Supa.acceptMessageRequest(conversationId, peerId);
                      _reloadConversations();
                    },
                    onDecline: () async {
                      final conversationId =
                          request['conversation_id'] as String?;
                      if (conversationId == null) return;
                      await Supa.declineMessageRequest(conversationId);
                      _reloadConversations();
                    },
                    onOpen: () {
                      final conversationId =
                          request['conversation_id'] as String?;
                      if (conversationId != null) {
                        context.go('/chat/$conversationId');
                      }
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _listFocusNode,
      onKeyEvent: _onListKeyEvent,
      child: _buildSmallScreenLayout(context),
    );
  }

  void focusSearch() => _searchFocusNode.requestFocus();

  KeyEventResult _onListKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (_selectionMode) {
        _exitSelection();
        return KeyEventResult.handled;
      }
      if (_searchFocusNode.hasFocus) _searchFocusNode.unfocus();
      _listFocusNode.unfocus();
      return KeyEventResult.handled;
    }
    if (!_selectionMode && _searchFocusNode.hasFocus) {
      return KeyEventResult.ignored;
    }
    if (_visibleConversations.isEmpty) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
        event.logicalKey == LogicalKeyboardKey.arrowUp) {
      final step = event.logicalKey == LogicalKeyboardKey.arrowDown ? 1 : -1;
      setState(() {
        _keyboardIndex =
            (_keyboardIndex + step).clamp(0, _visibleConversations.length - 1);
      });
      _listScrollController.animateTo(
        (_keyboardIndex * 76)
            .clamp(0.0, _listScrollController.position.maxScrollExtent)
            .toDouble(),
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
      );
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (_selectionMode) {
        _toggleSelection(_visibleConversations[_keyboardIndex].id);
      } else {
        _openConversation(_visibleConversations[_keyboardIndex]);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _openConversation(Conversation conversation) {
    if (_markedUnreadIds.remove(conversation.id)) {
      unawaited(ChatListState.setMarkedUnread(
        Supa.currentUser?.id,
        conversation.id,
        false,
      ));
    }
    final callback = widget.onConversationSelected;
    if (callback != null) {
      callback(conversation);
      return;
    }
    context.go('/chat/${conversation.id}', extra: conversation.toPeerProfile());
  }

  // ===== WhatsApp-style long-press selection & chat actions =====

  List<String> get _visibleConversationIds =>
      _visibleConversations.map((c) => c.id).toList();

  bool get _allSelectedArchived {
    if (_selectedConversationIds.isEmpty) return false;
    return _selectedConversationIds.every(
      (id) => _conversationFor(id)?.isArchived ?? false,
    );
  }

  void _enterSelection(String id) {
    setState(() => _selectedConversationIds.add(id));
  }

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedConversationIds.contains(id)) {
        _selectedConversationIds.remove(id);
      } else {
        _selectedConversationIds.add(id);
      }
    });
  }

  void _exitSelection() {
    setState(() => _selectedConversationIds.clear());
  }

  void _toggleSelectAll() {
    final ids = _visibleConversationIds;
    setState(() {
      if (ids.isNotEmpty && ids.every(_selectedConversationIds.contains)) {
        _selectedConversationIds.clear();
      } else {
        _selectedConversationIds.addAll(ids);
      }
    });
  }

  /// Runs one action for every selected chat, then reports the outcome.
  Future<void> _runSelectedAction(
    Future<void> Function(String id) action,
    String successMessage,
  ) async {
    final ids = _selectedConversationIds.toList();
    _exitSelection();
    var failures = 0;
    for (final id in ids) {
      try {
        await action(id);
      } catch (e) {
        failures++;
        debugPrint('Conversation action failed for $id: $e');
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          failures == 0 ? successMessage : '$successMessage · $failures failed',
        ),
      ),
    );
  }

  Future<void> _archiveSelected() async {
    final shouldArchive = !_allSelectedArchived;
    await _runSelectedAction(
      (id) => Supa.setConversationArchived(id, archived: shouldArchive),
      shouldArchive ? 'Chats archived' : 'Chats unarchived',
    );
  }

  Future<void> _markSelectedUnread() async {
    final ids = _selectedConversationIds.toList();
    _exitSelection();
    final accountId = Supa.currentUser?.id;
    for (final id in ids) {
      _markedUnreadIds.add(id);
      await ChatListState.setMarkedUnread(accountId, id, true);
    }
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Marked as unread')),
    );
  }

  Future<void> _confirmDeleteSelected() async {
    final count = _selectedConversationIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete chats?'),
        content: Text(
          count == 1
              ? 'This chat will be removed from your list only. The other '
                  'person keeps it.'
              : 'These $count chats will be removed from your list only. '
                  'The other people keep them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('DELETE'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _runSelectedAction(
      Supa.deleteConversationForMe,
      count == 1 ? 'Chat deleted' : 'Chats deleted',
    );
  }

  Widget _selectionAction({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    Color? color,
  }) {
    return IconButton(
      tooltip: tooltip,
      icon: Icon(icon, color: color, size: 21),
      onPressed: onPressed,
      constraints: const BoxConstraints.tightFor(width: 38, height: 42),
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
    );
  }

  /// Contextual action bar shown in place of the search field while selecting.
  Widget _buildSelectionBar() {
    final scheme = Theme.of(context).colorScheme;
    final count = _selectedConversationIds.length;
    final allSelected = _visibleConversationIds.isNotEmpty &&
        _visibleConversationIds.every(_selectedConversationIds.contains);
    final unarchive = _allSelectedArchived;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 8, 10, 4),
      child: Row(
        children: [
          _selectionAction(
            icon: Icons.close_rounded,
            tooltip: 'Cancel selection',
            onPressed: _exitSelection,
          ),
          const SizedBox(width: 2),
          Text(
            '$count selected',
            style: TextStyle(
              color: scheme.onSurface,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Spacer(),
          _selectionAction(
            icon: allSelected
                ? Icons.check_box_rounded
                : Icons.check_box_outline_blank_rounded,
            tooltip: allSelected ? 'Deselect all' : 'Select all',
            onPressed: _toggleSelectAll,
          ),
          _selectionAction(
            icon: unarchive ? Icons.unarchive_outlined : Icons.archive_outlined,
            tooltip: unarchive ? 'Unarchive' : 'Archive',
            onPressed: _archiveSelected,
          ),
          _selectionAction(
            icon: Icons.markunread_outlined,
            tooltip: 'Mark as unread',
            onPressed: _markSelectedUnread,
          ),
          _selectionAction(
            icon: Icons.delete_outline,
            tooltip: 'Delete for me',
            color: scheme.error,
            onPressed: _confirmDeleteSelected,
          ),
        ],
      ),
    );
  }

  Widget _buildArchivedCollapsedRow(int count) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        onTap: () => setState(() => _showArchived = true),
        leading: CircleAvatar(
          radius: 23,
          backgroundColor: scheme.surfaceContainerHighest,
          child: Icon(Icons.archive_outlined, color: scheme.primary, size: 21),
        ),
        title: Text(
          'Archived',
          style: TextStyle(
            color: scheme.onSurface,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          '$count ${count == 1 ? 'chat' : 'chats'}',
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
        ),
        trailing: Icon(
          Icons.keyboard_arrow_down_rounded,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildArchivedExpandedHeader(int count) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        onTap: () => setState(() => _showArchived = false),
        leading: CircleAvatar(
          radius: 23,
          backgroundColor: scheme.surfaceContainerHighest,
          child: Icon(Icons.archive_outlined, color: scheme.primary, size: 21),
        ),
        title: Text(
          'Archived',
          style: TextStyle(
            color: scheme.onSurface,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          '$count ${count == 1 ? 'chat' : 'chats'}',
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
        ),
        trailing: IconButton(
          tooltip: 'Back to chats',
          icon: Icon(
            Icons.keyboard_arrow_up_rounded,
            color: scheme.onSurfaceVariant,
          ),
          onPressed: () => setState(() => _showArchived = false),
        ),
      ),
    );
  }

  Widget _buildPeopleSearchResults() {
    if (_searchLoading) {
      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [_searchSkeleton()],
      );
    }
    if (_searchError != null) {
      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        children: [
          _searchErrorWidget(
            message: _searchError!,
            onRetry: () => _onSearchChanged(_search.text),
          ),
        ],
      );
    }
    final hasPeople = _searchResults.isNotEmpty;
    final hasMessages = _messageSearchResults.isNotEmpty;
    if (_searchCompleted && !hasPeople && !hasMessages) {
      return ListView(
        shrinkWrap: true,
        children: [
          _searchEmptyState(query: _search.text.trim(), onClear: _clearSearch),
        ],
      );
    }
    if (!hasPeople && !hasMessages) return const SizedBox.shrink();

    final children = <Widget>[];
    if (hasPeople) {
      children.add(_searchSectionHeader('People', _searchResults.length));
      for (var i = 0; i < _searchResults.length; i++) {
        final user = _searchResults[i];
        children.add(FadeSlideIn(
          key: ValueKey('person-${user.id}'),
          index: i.clamp(0, 7),
          child: _searchResultTile(
            user: user,
            query: sanitizeSearchTerm(_search.text),
            isOnline: Presence.isOnline(user.id),
            onTap: () => _onSearchResultTap(user),
            onProfileTap: () {
              _rememberSearch(_search.text);
              context.push('/profile/${user.id}');
            },
          ),
        ));
      }
    }
    if (hasMessages) {
      children
          .add(_searchSectionHeader('Messages', _messageSearchResults.length));
      for (var i = 0; i < _messageSearchResults.length; i++) {
        final hit = _messageSearchResults[i];
        children.add(FadeSlideIn(
          key: ValueKey('message-${hit['id']}'),
          index: i.clamp(0, 7),
          child: _messageSearchTile(hit),
        ));
      }
    }
    return ListView(
      key: const ValueKey('chats-search-results'),
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 8),
      children: children,
    );
  }

  Widget _searchSectionHeader(String label, int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '$count',
            style: TextStyle(
              color: Theme.of(context)
                  .colorScheme
                  .onSurfaceVariant
                  .withValues(alpha: 0.65),
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Conversation? _conversationFor(String? id) {
    if (id == null) return null;
    for (final conversation in _allConversations) {
      if (conversation.id == id) return conversation;
    }
    return null;
  }

  Widget _messageSearchTile(Map<String, dynamic> hit) {
    final conversationId = hit['conversation_id'] as String?;
    final conversation = _conversationFor(conversationId);
    final rawSnippet = (hit['snippet'] as String?)?.trim();
    final content = (hit['content'] as String?)?.trim() ?? '';
    final snippet =
        (rawSnippet == null || rawSnippet.isEmpty) ? content : rawSnippet;
    final plainSnippet =
        snippet.replaceAll('<mark>', '').replaceAll('</mark>', '');
    final createdAt = DateTime.tryParse(hit['created_at'] as String? ?? '');
    final query = sanitizeSearchTerm(_search.text);
    final title = conversation?.peerLabel ?? 'Conversation';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: PressScale(
        scaleFactor: 0.98,
        child: ListTile(
          leading: conversation != null
              ? _conversationAvatar(context, conversation)
              : CircleAvatar(
                  backgroundColor:
                      Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: Icon(
                    Icons.chat_bubble_outline,
                    color: Theme.of(context).colorScheme.primary,
                    size: 20,
                  ),
                ),
          title: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
          subtitle: SearchHighlightText(
            text: plainSnippet,
            query: query,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
              height: 1.35,
            ),
            highlightStyle: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          trailing: createdAt == null
              ? null
              : Text(
                  _formatConversationTimestamp(createdAt),
                  style: TextStyle(
                    color: Theme.of(context)
                        .colorScheme
                        .onSurfaceVariant
                        .withValues(alpha: 0.7),
                    fontSize: 10,
                  ),
                ),
          onTap: () {
            if (conversation != null) {
              _openConversation(conversation);
            } else if (conversationId != null) {
              context.go('/chat/$conversationId');
            }
          },
        ),
      ),
    );
  }

  Widget _buildSmallScreenLayout(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          children: [
            if (_selectionMode)
              _buildSelectionBar()
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(
                        app_colors.componentRadius(context)),
                    border: Border.all(
                      color: _searchFocusNode.hasFocus
                          ? Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.6)
                          : Theme.of(context)
                              .colorScheme
                              .outline
                              .withValues(alpha: 0.35),
                      width: 1.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.15),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: TextField(
                    controller: _search,
                    focusNode: _searchFocusNode,
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'Search people, chats, or messages...',
                      hintStyle: TextStyle(
                          color: Theme.of(context)
                              .colorScheme
                              .onSurfaceVariant
                              .withValues(alpha: 0.7),
                          fontSize: 14),
                      prefixIcon: Icon(Icons.search_rounded,
                          color: Theme.of(context).colorScheme.primary,
                          size: 22),
                      filled: false,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 13),
                      suffixIcon: _search.text.isNotEmpty
                          ? IconButton(
                              icon: Icon(Icons.clear_rounded,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                  size: 20),
                              onPressed: _clearSearch,
                              tooltip: 'Clear search',
                            )
                          : null,
                    ),
                    textInputAction: TextInputAction.search,
                    onSubmitted: _rememberSearch,
                    onChanged: _onSearchChanged,
                    onTapOutside: (_) => _searchFocusNode.unfocus(),
                  ),
                ),
              ),
            RecentPeopleSearches(
              controller: _search,
              focusNode: _searchFocusNode,
              accountId: _searchAccountId,
              onSelected: _selectRecentSearch,
            ),
            if (_search.text.trim().isNotEmpty && !_selectionMode)
              Flexible(flex: 2, child: _buildPeopleSearchResults()),
            if (_search.text.trim().isEmpty &&
                !_searchFocusNode.hasFocus &&
                !_selectionMode)
              FutureBuilder<List<FriendSuggestion>>(
                future: _suggestions,
                builder: (context, snapshot) {
                  final people = snapshot.data ?? const <FriendSuggestion>[];
                  if (people.isEmpty) return const SizedBox.shrink();
                  return SizedBox(
                    height: 104,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
                          child: Row(
                            children: [
                              Text(
                                'People you may know',
                                style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.4,
                                ),
                              ),
                              SizedBox(width: 8),
                              Icon(Icons.psychology_outlined,
                                  size: 13,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant
                                      .withValues(alpha: 0.6)),
                              const Spacer(),
                              TextButton.icon(
                                onPressed: () =>
                                    context.push('/suggest-friends'),
                                icon: Icon(Icons.chevron_right,
                                    size: 16,
                                    color:
                                        Theme.of(context).colorScheme.primary),
                                label: Text('See all',
                                    style: TextStyle(
                                      color:
                                          Theme.of(context).colorScheme.primary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    )),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 2),
                            physics: const BouncingScrollPhysics(),
                            children: [
                              for (int idx = 0;
                                  idx < people.take(8).length;
                                  idx++)
                                FadeSlideIn(
                                  index: idx,
                                  offset: const Offset(0.08, 0),
                                  child: _suggestionTile(
                                    user: people[idx],
                                    onTap: () => _startDM(people[idx].userId),
                                    onLongPress: () => context
                                        .push('/profile/${people[idx].userId}'),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            if (_search.text.trim().isEmpty &&
                !_searchFocusNode.hasFocus &&
                !_selectionMode)
              _messageRequestsSection(context),
            if (_search.text.trim().isEmpty &&
                !_searchFocusNode.hasFocus &&
                !_selectionMode)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 0),
                child: FeatureNudge(
                  flagKey: 'discover',
                  title: 'Explore what BRO can do',
                  body:
                      'Groups, status, voice & video calls, and social discovery — all in one app.',
                  actionLabel: 'Find people',
                  actionRoute: '/suggest-friends',
                  icon: Icons.explore_outlined,
                ),
              ),
            const SizedBox(height: 4),
            Expanded(
              child: RefreshIndicator(
                key: _refreshKey,
                onRefresh: _onRefresh,
                color: Theme.of(context).colorScheme.primary,
                backgroundColor: Theme.of(context)
                    .colorScheme
                    .primary
                    .withValues(alpha: 0.12),
                child: StreamBuilder<List<Conversation>>(
                  stream: _conversations,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting &&
                        !snapshot.hasData) {
                      return const ListSkeleton(label: 'Loading chats');
                    }
                    if (snapshot.hasError) {
                      return _ErrorState(
                          message: "Your chats didn't load",
                          detail: kLoadFailedDetail,
                          onRetry: _reloadConversations);
                    }
                    final allConversations =
                        Supa.sortConversationsByRecent(snapshot.data ?? []);
                    _allConversations = allConversations;
                    Presence.setListPeers(
                        allConversations.map((c) => c.peerId));
                    // Phase 2: pre-create per-conversation Android channels so
                    // FCM payloads with dynamic channel IDs are never dropped.
                    unawaited(NotificationChannels.precreateChannels(
                        allConversations));
                    final rawQuery = _search.text.trim();
                    final normalizedQuery = sanitizeSearchTerm(rawQuery);
                    final filterQuery = normalizedQuery.toLowerCase();
                    final conversations = rawQuery.isEmpty
                        ? allConversations
                        : filterQuery.isEmpty
                            ? <Conversation>[]
                            : allConversations.where((c) {
                                final name = c.peerLabel.toLowerCase();
                                final username = c.peerUsername?.toLowerCase();
                                return name.contains(filterQuery) ||
                                    (username?.contains(filterQuery) ?? false);
                              }).toList();
                    _visibleConversations = conversations;
                    if (_keyboardIndex >= conversations.length) {
                      _keyboardIndex =
                          conversations.isEmpty ? 0 : conversations.length - 1;
                    }
                    if (conversations.isEmpty && allConversations.isNotEmpty) {
                      return Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.search_off_rounded,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                  size: 40),
                              SizedBox(height: 14),
                              Text(
                                'No chats match\n"${_search.text.trim()}"',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color:
                                        Theme.of(context).colorScheme.onSurface,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    height: 1.4),
                              ),
                              SizedBox(height: 6),
                              Text(
                                'Try searching by username above to find them.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                    fontSize: 13,
                                    height: 1.4),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    if (allConversations.isEmpty) {
                      return Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 72,
                                height: 72,
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .outline),
                                ),
                                child: Center(
                                  child: Icon(Icons.forum_outlined,
                                      color:
                                          Theme.of(context).colorScheme.primary,
                                      size: 36),
                                ),
                              ),
                              SizedBox(height: 18),
                              Text('No chats yet',
                                  style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w600)),
                              SizedBox(height: 6),
                              Text(
                                  'Search for users or pick from suggestions above to start messaging.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                      fontSize: 13,
                                      height: 1.4)),
                              SizedBox(height: 16),
                              FilledButton.tonalIcon(
                                onPressed: () =>
                                    _searchFocusNode.requestFocus(),
                                style: FilledButton.styleFrom(
                                  backgroundColor:
                                      Theme.of(context).colorScheme.surface,
                                  foregroundColor:
                                      Theme.of(context).colorScheme.primary,
                                ),
                                icon: Icon(Icons.person_search_outlined,
                                    size: 18),
                                label: Text('Find someone',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w600)),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    // Per-user archive state comes from the list RPC. Split the
                    // list into active chats and the collapsible Archived section.
                    final active =
                        conversations.where((c) => !c.isArchived).toList();
                    final archived =
                        conversations.where((c) => c.isArchived).toList();
                    _visibleConversations = [
                      if (_showArchived) ...archived,
                      ...active,
                    ];
                    if (_keyboardIndex >= _visibleConversations.length) {
                      _keyboardIndex = _visibleConversations.isEmpty
                          ? 0
                          : _visibleConversations.length - 1;
                    }

                    final rows = <Widget>[];
                    if (archived.isNotEmpty) {
                      if (_showArchived) {
                        rows.add(FadeSlideIn(
                          index: 0,
                          child: _buildArchivedExpandedHeader(archived.length),
                        ));
                        for (var i = 0; i < archived.length; i++) {
                          rows.add(FadeSlideIn(
                            key: ValueKey('archived-${archived[i].id}'),
                            index: (i + 1).clamp(0, 8),
                            child: _buildConversationTile(
                              archived[i],
                              query: normalizedQuery,
                              archived: true,
                            ),
                          ));
                        }
                        if (active.isNotEmpty) {
                          rows.add(const Divider(
                            height: 1,
                            indent: 16,
                            endIndent: 16,
                          ));
                        }
                      } else {
                        rows.add(FadeSlideIn(
                          index: 0,
                          child: _buildArchivedCollapsedRow(archived.length),
                        ));
                      }
                    }
                    if (active.isEmpty && _showArchived) {
                      rows.add(const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: Text('No active chats')),
                      ));
                    }
                    for (var i = 0; i < active.length; i++) {
                      rows.add(FadeSlideIn(
                        key: ValueKey(active[i].id),
                        index: (i + (archived.isNotEmpty ? 1 : 0)).clamp(0, 8),
                        child: _buildConversationTile(
                          active[i],
                          query: normalizedQuery,
                        ),
                      ));
                    }
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 720),
                        child: ListView.builder(
                          controller: _listScrollController,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          itemCount: rows.length,
                          itemBuilder: (_, i) => rows[i],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConversationTile(
    Conversation conv, {
    required String query,
    bool archived = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final lastMessage = conv.lastMessage;
    final lastMessageAt = conv.lastMessageAt;
    final selected = _selectedConversationIds.contains(conv.id);
    final locallyUnread = _markedUnreadIds.contains(conv.id);
    final unread = (locallyUnread || conv.unreadCount > 0) && !_selectionMode;
    final unreadLabel = locallyUnread && conv.unreadCount == 0
        ? '1'
        : (conv.unreadCount > 99 ? '99+' : '${conv.unreadCount}');
    final avatar = _conversationAvatar(context, conv);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: PressScale(
        scaleFactor: 0.98,
        child: ListTile(
          leading: _selectionMode
              ? Stack(
                  alignment: Alignment.bottomRight,
                  children: [
                    avatar,
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: selected ? scheme.primary : scheme.surface,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected ? scheme.primary : scheme.outline,
                          width: 2,
                        ),
                      ),
                      child: selected
                          ? Icon(Icons.check, size: 13, color: scheme.onPrimary)
                          : null,
                    ),
                  ],
                )
              : avatar,
          title: Row(
            children: [
              Expanded(
                child: SearchHighlightText(
                  text: conv.peerLabel,
                  query: query,
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontWeight: unread ? FontWeight.w700 : FontWeight.w600,
                    fontSize: 15,
                  ),
                  highlightStyle: TextStyle(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (archived)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Icon(Icons.archive_outlined,
                      size: 14, color: scheme.onSurfaceVariant),
                ),
              if (lastMessageAt != null)
                Text(
                  _formatConversationTimestamp(lastMessageAt),
                  style: TextStyle(
                    color: unread ? scheme.primary : scheme.onSurfaceVariant,
                    fontWeight: unread ? FontWeight.w600 : FontWeight.normal,
                    fontSize: 11,
                  ),
                ),
            ],
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: Presence.watchGamePlaying(conv.peerId),
                builder: (_, __, ___) {
                  final game = Presence.game(conv.peerId);
                  final label = game?.playingLabel;
                  if (label == null) return const SizedBox.shrink();
                  return Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: scheme.primary.withValues(alpha: 0.9),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  );
                },
              ),
              if (conv.peerUsername != null && lastMessage == null)
                Text(
                  '@${conv.peerUsername}',
                  style: TextStyle(
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
                    fontSize: 11,
                  ),
                ),
              if (lastMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: AnimatedSwitcher(
                    duration: reduceMotionOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: animation.drive(
                          Tween<Offset>(
                            begin: const Offset(0, 0.08),
                            end: Offset.zero,
                          ),
                        ),
                        child: child,
                      ),
                    ),
                    child: Text(
                      lastMessage.startsWith('attachment:')
                          ? '📎 Attachment'
                          : (lastMessage.startsWith('voice:')
                              ? '🎤 Voice note'
                              : lastMessage),
                      key: ValueKey(lastMessage),
                      style: TextStyle(
                        color:
                            unread ? scheme.onSurface : scheme.onSurfaceVariant,
                        fontWeight:
                            unread ? FontWeight.w500 : FontWeight.normal,
                        fontSize: 13,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
            ],
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (conv.isLocked)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Icon(Icons.lock_outline_rounded,
                      size: 15, color: scheme.onSurfaceVariant),
                ),
              if (conv.missedCallCount > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Icon(Icons.call_missed, size: 16, color: scheme.error),
                ),
              AnimatedSwitcher(
                duration: reduceMotionOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                transitionBuilder: (child, animation) => ScaleTransition(
                  scale: animation.drive(Tween<double>(begin: 0.88, end: 1)),
                  child: FadeTransition(opacity: animation, child: child),
                ),
                child: unread
                    ? Container(
                        key: const ValueKey('unread'),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 3),
                        constraints:
                            const BoxConstraints(minWidth: 20, minHeight: 20),
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          borderRadius: BorderRadius.circular(10),
                          boxShadow: [
                            BoxShadow(
                              color: scheme.primary.withValues(alpha: 0.4),
                              blurRadius: 8,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: AnimatedSwitcher(
                          duration: reduceMotionOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 160),
                          transitionBuilder: (child, animation) =>
                              ScaleTransition(
                            scale: animation.drive(
                              Tween<double>(begin: 0.8, end: 1),
                            ),
                            child: FadeTransition(
                                opacity: animation, child: child),
                          ),
                          child: Text(
                            unreadLabel,
                            key: ValueKey(unreadLabel),
                            style: TextStyle(
                              color: scheme.onPrimary,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : const SizedBox.shrink(key: ValueKey('read')),
              ),
            ],
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          tileColor: selected
              ? scheme.primary.withValues(alpha: 0.12)
              : (unread
                  ? scheme.primary.withValues(alpha: 0.04)
                  : Colors.transparent),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          onTap: () {
            if (_selectionMode) {
              _toggleSelection(conv.id);
            } else {
              _openConversation(conv);
            }
          },
          hoverColor: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
          focusColor: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
          selected: selected || widget.selectedId == conv.id,
          selectedTileColor: scheme.primary.withValues(alpha: 0.08),
          onLongPress: () => _enterSelection(conv.id),
        ),
      ),
    );
  }

  void _reloadConversations() {
    if (mounted) setState(() => _conversations = Supa.watchConversations());
  }

  Future<void> _onRefresh() async {
    _reloadConversations();
    _reloadSuggestions();
  }

  // ===== Search UI Components =====

  /// Skeleton loader for search results.
  Widget _searchSkeleton() {
    final scheme = Theme.of(context).colorScheme;
    final block = scheme.onSurface.withValues(alpha: 0.08);
    return Column(
      children: List.generate(4, (index) {
        return Shimmer(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration:
                      BoxDecoration(color: block, shape: BoxShape.circle),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 140,
                        height: 14,
                        decoration: BoxDecoration(
                          color: block,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      SizedBox(height: 6),
                      Container(
                        width: 100,
                        height: 12,
                        decoration: BoxDecoration(
                          color: block,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  /// Error state for search.
  Widget _searchErrorWidget(
      {required String message, required VoidCallback onRetry}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context)
            .colorScheme
            .onSurfaceVariant
            .withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: Theme.of(context)
                .colorScheme
                .onSurfaceVariant
                .withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded,
              color: Theme.of(context).colorScheme.onSurfaceVariant, size: 20),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 13,
                  height: 1.4),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.primary,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            ),
            child: Text('Retry', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  /// Empty state for search results.
  Widget _searchEmptyState(
      {required String query, required VoidCallback onClear}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              shape: BoxShape.circle,
              border: Border.all(
                  color: Theme.of(context)
                      .colorScheme
                      .outline
                      .withValues(alpha: 0.3)),
            ),
            child: Icon(Icons.person_search_rounded,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                size: 32),
          ),
          SizedBox(height: 14),
          Text(
            'No results for "$query"',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w600,
              fontSize: 16,
              height: 1.3,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Try a different name or @username',
            textAlign: TextAlign.center,
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 13,
                height: 1.4),
          ),
          SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: onClear,
            icon: Icon(Icons.clear_rounded, size: 18),
            label: Text('Clear search',
                style: TextStyle(fontWeight: FontWeight.w600)),
            style: OutlinedButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.primary,
              side: BorderSide(
                  color: Theme.of(context)
                      .colorScheme
                      .primary
                      .withValues(alpha: 0.5)),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24)),
            ),
          ),
        ],
      ),
    );
  }

  /// Individual search result tile.
  Widget _searchResultTile({
    required Profile user,
    required String query,
    required bool isOnline,
    required VoidCallback onTap,
    required VoidCallback onProfileTap,
  }) {
    return PressScale(
      scaleFactor: 0.98,
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: Theme.of(context)
                  .colorScheme
                  .outline
                  .withValues(alpha: 0.25)),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  // Avatar with online indicator
                  GestureDetector(
                    onTap: onProfileTap,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Avatar(
                          name: user.peerInitial,
                          url: user.avatarUrl,
                          size: 48,
                        ),
                        if (isOnline)
                          Positioned(
                            right: -2,
                            bottom: -2,
                            child: Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.tertiary,
                                shape: BoxShape.circle,
                                border: Border.all(
                                    color:
                                        Theme.of(context).colorScheme.surface,
                                    width: 2),
                                boxShadow: [
                                  BoxShadow(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .tertiary
                                        .withValues(alpha: 0.4),
                                    blurRadius: 4,
                                    offset: const Offset(0, 1),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(width: 12),
                  // Name and username
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SearchHighlightText(
                          text: user.label,
                          query: query,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                            fontWeight: FontWeight.w600,
                            fontSize: 15.5,
                          ),
                          highlightStyle: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w700,
                            fontSize: 15.5,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        SizedBox(height: 3),
                        SearchHighlightText(
                          text: '@${user.username}',
                          query: query,
                          style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                              fontSize: 12.5),
                          highlightStyle: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .primary
                                .withValues(alpha: 0.85),
                            fontSize: 12.5,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  // Message button
                  PressScale(
                    scaleFactor: 0.92,
                    onTap: onTap,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.chat_bubble_outline_rounded,
                              size: 16,
                              color: Theme.of(context).colorScheme.primary),
                          SizedBox(width: 6),
                          Text(
                            'Message',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.primary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Suggestion tile for 'People you may know' section.
  Widget _suggestionTile({
    required FriendSuggestion user,
    required VoidCallback onTap,
    required VoidCallback onLongPress,
  }) {
    final isOnline = user.isOnline;
    return PressScale(
      scaleFactor: 0.94,
      onTap: onTap,
      onLongPress: onLongPress,
      child: SizedBox(
        width: 72,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  padding: const EdgeInsets.all(1.5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.3),
                      width: 1.2,
                    ),
                  ),
                  child: Avatar(
                    name: user.peerInitial,
                    url: user.avatarUrl,
                    size: 42,
                  ),
                ),
                if (isOnline)
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: 11,
                      height: 11,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.tertiary,
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: Theme.of(context).colorScheme.surface,
                            width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(height: 4),
            Text(
              '@${user.username}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The desktop detail pane empty state: explains the workspace and offers
/// the same discovery actions used elsewhere (find people / invite circle).
class _DetailEmptyState extends StatelessWidget {
  const _DetailEmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  shape: BoxShape.circle,
                  border:
                      Border.all(color: Theme.of(context).colorScheme.outline),
                ),
                child: Center(
                  child: Icon(Icons.forum_outlined,
                      color: Theme.of(context).colorScheme.primary, size: 44),
                ),
              ),
              SizedBox(height: 22),
              Text(
                'Your conversations start here',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                ),
              ),
              SizedBox(height: 8),
              Text(
                'Pick a chat from the list, or find someone new to talk to.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
              SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  onPressed: () => context.go('/conversations'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    shape: const StadiumBorder(),
                  ),
                  icon: Icon(Icons.person_search_outlined, size: 20),
                  label: Text('Find people',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
