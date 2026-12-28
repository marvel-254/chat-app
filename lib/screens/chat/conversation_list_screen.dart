import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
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
import '../../theme/bro_visual.dart';
import '../../navigation/navigation_controller.dart';
import 'widgets/avatar.dart';
import '../../widgets/status_ring_avatar.dart';
import '../../widgets/responsive_app_shell.dart';
import '../../widgets/desktop_workspace_shell.dart';
import '../../widgets/bro_glass_surface.dart';
import '../../widgets/bro_dashboard_hero.dart';
import '../../widgets/recent_people_searches.dart';
import '../../services/push_notifications.dart';
import '../../ui/motion.dart';
import '../../widgets/search_highlight.dart';
import '../../services/notification_channels.dart';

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
            Icon(PhosphorIconsRegular.cloudSlash,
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
              icon: Icon(PhosphorIconsRegular.arrowClockwise),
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
        icon: Icon(PhosphorIconsRegular.slidersHorizontal),
        tooltip: 'Settings',
        onPressed: () => context.push('/settings'),
      ),
      IconButton(
        icon: Icon(PhosphorIconsRegular.signOut),
        tooltip: 'Sign out',
        onPressed: () => _signOutFromShell(context),
      ),
    ];
    return LayoutBuilder(builder: (context, _) {
      if (MediaQuery.sizeOf(context).width >= app_colors.desktopWideBreakpoint) {
        return DesktopWorkspaceShell(
          navIndex: 0,
          ambientEnabled: false,
          ambientTexture: false,
          listTitle: 'Chats',
          listActions: actions,
          detailTitle: 'No conversation selected',
          detailSubtitle: 'Pick a chat from the list, or start a new one below',
          detailPane: const _DetailEmptyState(),
          listPane: ConversationListPane(
            key: paneKey,
            embedded: true,
            onConversationSelected: (conv) =>
                NavigationController.openChat(context, conv.id, extra: conv.toPeerProfile()),
          ),
        );
      }
      return ResponsiveAppShell(
        title: 'Chats',
        subtitle: 'Your conversations and new contacts',
        navIndex: 0,
        contentPadding: EdgeInsets.zero,
        contentMaxWidth: double.infinity,
        ambientEnabled: false,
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
          child: Icon(PhosphorIconsRegular.pencilSimple, size: 22),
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
    this.busy = false,
  });

  final Map<String, dynamic> request;
  final Future<void> Function() onAccept;
  final Future<void> Function() onDecline;
  final VoidCallback onOpen;
  final bool busy;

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
      onTap: busy ? null : onOpen,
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
      trailing: busy
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Wrap(
              spacing: 2,
              children: [
                IconButton(
                  tooltip: 'Decline',
                  onPressed: () => onDecline(),
                  icon: Icon(PhosphorIconsRegular.x,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      size: 20),
                ),
                IconButton(
                  tooltip: 'Accept',
                  onPressed: () => onAccept(),
                  icon: Icon(PhosphorIconsRegular.checkCircle,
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
  late Stream<List<Map<String, dynamic>>> _messageRequests =
      Supa.watchMessageRequests();
  final Set<String> _requestBusy = <String>{};
  StreamSubscription<List<StatusPost>>? _statusSub;
  Set<String> _statusUserIds = {};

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
      if (mounted) NavigationController.openChat(context, conv.id);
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
    final avatar = ValueListenableBuilder<int>(
      valueListenable: Presence.epoch,
      builder: (_, __, ___) => Avatar(
        name: conv.peerInitial,
        url: conv.peerAvatarUrl,
        size: 46,
        showOnlineDot: Presence.isOnline(conv.peerId),
      ),
    );
    if (hasStatus) {
      return StatusRingAvatar(
        size: 46,
        onTap: () => context.push('/status/view/${conv.peerId}'),
        child: avatar,
      );
    }
    return GestureDetector(
      onTap: conv.peerId != null
          ? () => context.push('/profile/${conv.peerId}')
          : null,
      child: avatar,
    );
  }

  Future<void> _respondToMessageRequest(
      Map<String, dynamic> request, bool accept) async {
    final conversationId = request['conversation_id'] as String?;
    if (conversationId == null || _requestBusy.contains(conversationId)) return;
    setState(() => _requestBusy.add(conversationId));
    try {
      if (accept) {
        await Supa.acceptMessageRequest(conversationId);
      } else {
        await Supa.declineMessageRequest(conversationId);
      }
      Supa.triggerConversationRefresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(accept
              ? "Couldn't accept that request. Please try again."
              : "Couldn't decline that request. Please try again."),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _requestBusy.remove(conversationId));
      }
    }
  }

  Widget _messageRequestsSection(BuildContext context) {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: _messageRequests,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    "Couldn't load message requests",
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                      fontSize: 13,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    Supa.triggerConversationRefresh();
                    setState(() {
                      _messageRequests = Supa.watchMessageRequests();
                    });
                  },
                  child: const Text('Retry'),
                ),
              ],
            ),
          );
        }
        final requests = snapshot.data ?? const <Map<String, dynamic>>[];
        if (requests.isEmpty) return const SizedBox.shrink();
        for (final request in requests) {
          final conversationId = request['conversation_id'] as String?;
          if (conversationId != null) {
            unawaited(NotificationChannels.ensureConversationChannel(
                conversationId));
          }
        }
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
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                  child: Text('Message requests',
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontWeight: FontWeight.w700,
                          fontSize: 14)),
                ),
                for (final request in requests.take(5))
                  _MessageRequestTile(
                    request: request,
                    busy: _requestBusy.contains(
                        request['conversation_id'] as String?),
                    onAccept: () =>
                        _respondToMessageRequest(request, true),
                    onDecline: () =>
                        _respondToMessageRequest(request, false),
                    onOpen: () {
                      final conversationId =
                          request['conversation_id'] as String?;
                      if (conversationId != null) {
                        NavigationController.openChat(context, conversationId);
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
    final content = Focus(
      focusNode: _listFocusNode,
      onKeyEvent: _onListKeyEvent,
      child: _buildSmallScreenLayout(context),
    );
    final styledContent = DefaultTextStyle(
      style: BroType.bodySmall(Theme.of(context)),
      child: content,
    );
    if (widget.embedded) return styledContent;
    return BroGlassSurface(
      borderRadius: BroSpacing.md,
      opacity: 0.52,
      fallbackOpacity: 0.94,
      enableShadow: false,
      child: styledContent,
    );
  }

  void focusSearch() => _searchFocusNode.requestFocus();

  KeyEventResult _onListKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (_searchFocusNode.hasFocus) _searchFocusNode.unfocus();
      _listFocusNode.unfocus();
      return KeyEventResult.handled;
    }
    if (_searchFocusNode.hasFocus || _visibleConversations.isEmpty) {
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
        (_keyboardIndex * 88)
            .clamp(0.0, _listScrollController.position.maxScrollExtent)
            .toDouble(),
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
      );
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      _openConversation(_visibleConversations[_keyboardIndex]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _openConversation(Conversation conversation) {
    final callback = widget.onConversationSelected;
    if (callback != null) {
      callback(conversation);
      return;
    }
    NavigationController.openChat(context, conversation.id, extra: conversation.toPeerProfile());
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
      padding: const EdgeInsets.symmetric(horizontal: BroSpacing.xs, vertical: BroSpacing.xs),
      child: PressScale(
        scaleFactor: 0.98,
        child: BroGlassStyles.conversationCard(
          child: ListTile(
            leading: conversation != null
              ? _conversationAvatar(context, conversation)
              : CircleAvatar(
                  backgroundColor:
                      Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: Icon(
                    PhosphorIconsRegular.chatCircle,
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
              NavigationController.openChat(context, conversationId);
            }
          },
          ),
        ),
      ),
    );
  }

  Widget _buildSmallScreenLayout(BuildContext context) {
    return Column(
      children: [
        // Keep the existing conversation controls usable on short phones;
        // the login flow uses the same compact-height threshold.
        if (!widget.embedded && MediaQuery.sizeOf(context).height >= 700)
          BroDashboardHero(
            compact: MediaQuery.sizeOf(context).width < 600,
            onNewMessage: () => context.push('/suggest-friends'),
          ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: SizedBox.expand(
                child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.58),
                  borderRadius: BorderRadius.circular(app_colors.componentRadius(context)),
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
                    prefixIcon: Icon(PhosphorIconsRegular.magnifyingGlass,
                        color: Theme.of(context).colorScheme.primary, size: 22),
                    filled: false,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 13),
                    suffixIcon: _search.text.isNotEmpty
                        ? IconButton(
                            icon: Icon(PhosphorIconsRegular.x,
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
            if (_search.text.trim().isNotEmpty)
              Flexible(flex: 2, child: _buildPeopleSearchResults()),
            if (_search.text.trim().isEmpty && !_searchFocusNode.hasFocus)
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
                              Icon(PhosphorIconsRegular.users,
                                  size: 13,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant
                                      .withValues(alpha: 0.6)),
                              const Spacer(),
                              TextButton.icon(
                                onPressed: () =>
                                    context.push('/suggest-friends'),
                                icon: Icon(PhosphorIconsRegular.caretRight,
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
            if (_search.text.trim().isEmpty && !_searchFocusNode.hasFocus)
              _messageRequestsSection(context),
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
                              Icon(PhosphorIconsRegular.magnifyingGlass,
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
                                  child: Icon(PhosphorIconsRegular.chats,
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
                                icon: Icon(PhosphorIconsRegular.userPlus,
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
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 760),
                        child: ListView.builder(
                          controller: _listScrollController,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          itemCount: conversations.length,
                          itemBuilder: (_, i) {
                            final conv = conversations[i];
                            final lastMessage = conv.lastMessage;
                            final lastMessageAt = conv.lastMessageAt;
                            final unread = conv.unreadCount > 0;
                            final unreadLabel = conv.unreadCount > 99
                                ? '99+'
                                : '${conv.unreadCount}';
                            return FadeSlideIn(
                              key: ValueKey(conv.id),
                              index: i.clamp(0, 8),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: BroSpacing.xs,
                                    vertical: BroSpacing.xs),
                                child: PressScale(
                                  scaleFactor: 0.98,
                                  child: BroGlassStyles.conversationCard(
                                    child: ListTile(
                                      leading: _conversationAvatar(context, conv),
                                    title: Row(
                                      children: [
                                        Expanded(
                                          child: SearchHighlightText(
                                            text: conv.peerLabel,
                                            query: normalizedQuery,
                                            style: TextStyle(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurface,
                                              fontWeight: unread
                                                  ? FontWeight.w700
                                                  : FontWeight.w600,
                                              fontSize: 16,
                                            ),
                                            highlightStyle: TextStyle(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .primary,
                                              fontWeight: FontWeight.w700,
                                              fontSize: 16,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        if (lastMessageAt != null)
                                          Text(
                                            _formatConversationTimestamp(
                                                lastMessageAt),
                                            style: TextStyle(
                                              color: unread
                                                  ? Theme.of(context)
                                                      .colorScheme
                                                      .primary
                                                  : Theme.of(context)
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                              fontWeight: unread
                                                  ? FontWeight.w600
                                                  : FontWeight.normal,
                                              fontSize: 12,
                                            ),
                                          ),
                                      ],
                                    ),
                                    subtitle: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (conv.isOutgoingMessageRequest)
                                          Text(
                                            'Request sent',
                                            style: TextStyle(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .primary,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        if (conv.requestStatus == 'declined')
                                          Text(
                                            'Request declined',
                                            style: TextStyle(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .error,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ValueListenableBuilder<int>(
                                          valueListenable: Presence.epoch,
                                          builder: (_, __, ___) {
                                            final game =
                                                Presence.game(conv.peerId);
                                            final label = game?.playingLabel;
                                            if (label == null) {
                                              return const SizedBox.shrink();
                                            }
                                            return Text(
                                              label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .primary
                                                    .withValues(alpha: 0.9),
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            );
                                          },
                                        ),
                                        if (conv.peerUsername != null &&
                                            lastMessage == null)
                                          Text(
                                            '@${conv.peerUsername}',
                                            style: TextStyle(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurfaceVariant
                                                  .withValues(alpha: 0.8),
                                              fontSize: 11,
                                            ),
                                          ),
                                        if (lastMessage != null)
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(top: 2),
                                            child: AnimatedSwitcher(
                                              duration: reduceMotionOf(context)
                                                  ? Duration.zero
                                                  : const Duration(
                                                      milliseconds: 180),
                                              transitionBuilder:
                                                  (child, animation) =>
                                                      FadeTransition(
                                                opacity: animation,
                                                child: SlideTransition(
                                                  position: animation.drive(
                                                    Tween<Offset>(
                                                      begin:
                                                          const Offset(0, 0.08),
                                                      end: Offset.zero,
                                                    ),
                                                  ),
                                                  child: child,
                                                ),
                                              ),
                                              child: Text(
                                                lastMessage.startsWith(
                                                        'attachment:')
                                                    ? '📎 Attachment'
                                                    : (lastMessage.startsWith(
                                                            'voice:')
                                                        ? '🎤 Voice note'
                                                        : lastMessage),
                                                key: ValueKey(lastMessage),
                                                style: TextStyle(
                                                  color: unread
                                                      ? Theme.of(context)
                                                          .colorScheme
                                                          .onSurface
                                                      : Theme.of(context)
                                                          .colorScheme
                                                          .onSurfaceVariant,
                                                  fontWeight: unread
                                                      ? FontWeight.w500
                                                      : FontWeight.normal,
                                                  fontSize: 14,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    trailing: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        if (conv.isLocked)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                                bottom: 4),
                                            child: Icon(
                                                PhosphorIconsRegular.shieldCheck,
                                                size: 15,
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onSurfaceVariant),
                                          ),
                                        if (conv.missedCallCount > 0)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                                bottom: 4),
                                            child: Icon(PhosphorIconsRegular.phoneX,
                                                size: 16,
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .error),
                                          ),
                                        AnimatedSwitcher(
                                          duration: reduceMotionOf(context)
                                              ? Duration.zero
                                              : const Duration(
                                                  milliseconds: 180),
                                          transitionBuilder:
                                              (child, animation) =>
                                                  ScaleTransition(
                                            scale: animation.drive(
                                              Tween<double>(
                                                begin: 0.88,
                                                end: 1,
                                              ),
                                            ),
                                            child: FadeTransition(
                                              opacity: animation,
                                              child: child,
                                            ),
                                          ),
                                          child: unread
                                              ? Container(
                                                  key: const ValueKey('unread'),
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 7,
                                                      vertical: 3),
                                                  constraints:
                                                      const BoxConstraints(
                                                          minWidth: 20,
                                                          minHeight: 20),
                                                  decoration: BoxDecoration(
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .primary,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            10),
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color: Theme.of(context)
                                                            .colorScheme
                                                            .primary
                                                            .withValues(
                                                                alpha: 0.4),
                                                        blurRadius: 8,
                                                        offset:
                                                            const Offset(0, 1),
                                                      ),
                                                    ],
                                                  ),
                                                  child: AnimatedSwitcher(
                                                    duration:
                                                        reduceMotionOf(context)
                                                            ? Duration.zero
                                                            : const Duration(
                                                                milliseconds:
                                                                    160),
                                                    transitionBuilder:
                                                        (child, animation) =>
                                                            ScaleTransition(
                                                      scale: animation.drive(
                                                        Tween<double>(
                                                          begin: 0.8,
                                                          end: 1,
                                                        ),
                                                      ),
                                                      child: FadeTransition(
                                                        opacity: animation,
                                                        child: child,
                                                      ),
                                                    ),
                                                    child: Text(
                                                      unreadLabel,
                                                      key:
                                                          ValueKey(unreadLabel),
                                                      style: TextStyle(
                                                          color:
                                                              Theme.of(context)
                                                                  .colorScheme
                                                                  .onPrimary,
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.w800),
                                                      textAlign:
                                                          TextAlign.center,
                                                    ),
                                                  ),
                                                )
                                              : const SizedBox.shrink(
                                                  key: ValueKey('read'),
                                                ),
                                        ),
                                      ],
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                    tileColor: unread
                                        ? Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: 0.10)
                                        : Colors.transparent,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 8),
                                    onTap: () => _openConversation(conv),
                                    hoverColor: Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHighest
                                        .withValues(alpha: 0.28),
                                    focusColor: Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHighest
                                        .withValues(alpha: 0.28),
                                    selected: widget.selectedId == conv.id,
                                    selectedTileColor: Theme.of(context)
                                        .colorScheme
                                        .primary
                                        .withValues(alpha: 0.18),
                                      onLongPress: conv.peerId != null
                                          ? () => context
                                              .push('/profile/${conv.peerId}')
                                          : null,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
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
            ),
          ),
        ),
      ],
    );
  }

  void _reloadConversations() {
    Supa.triggerConversationRefresh();
    if (mounted) {
      setState(() {
        _conversations = Supa.watchConversations();
        _messageRequests = Supa.watchMessageRequests();
      });
    }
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
          Icon(PhosphorIconsRegular.cloudSlash,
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
            child: Icon(PhosphorIconsRegular.userPlus,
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
            icon: Icon(PhosphorIconsRegular.x, size: 18),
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
        child: BroGlassStyles.conversationCard(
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
                          digitalConfig: user.avatarConfig,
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
                          Icon(PhosphorIconsRegular.chatCircle,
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
                    digitalConfig: user.avatarConfig,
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
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
          horizontal: BroSpacing.lg,
          vertical: BroSpacing.md,
        ),
        child: Column(
          children: [
            BroDashboardHero(
              compact: false,
              onNewMessage: () => context.push('/suggest-friends'),
            ),
            Padding(
              padding: const EdgeInsets.all(BroSpacing.lg),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Your conversations start here',
                        textAlign: TextAlign.center,
                        style: BroType.sectionTitle(theme),
                      ),
                      const SizedBox(height: BroSpacing.sm),
                      Text(
                        'Pick a chat from the list, or find someone new to talk to.',
                        textAlign: TextAlign.center,
                        style: BroType.bodySmall(theme),
                      ),
                      const SizedBox(height: BroSpacing.lg),
                      SizedBox(
                        width: double.infinity,
                        height: 56,
                        child: FilledButton.icon(
                          onPressed: () => context.go('/conversations'),
                          style: FilledButton.styleFrom(
                            backgroundColor: theme.colorScheme.primary,
                            foregroundColor: theme.colorScheme.onPrimary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(BroSpacing.md),
                            ),
                          ),
                          icon: const Icon(PhosphorIconsRegular.userPlus, size: 20),
                          label: Text('Find people', style: BroType.button(theme)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
