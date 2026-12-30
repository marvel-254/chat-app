// Followers / Following screen.
// Full-page people lists with search, pagination, pull-to-refresh and a
// responsive two-pane desktop layout. Uses the shared BRO design tokens.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart' as app_colors;
import '../ui/states.dart';
import '../ui/motion.dart';
import '../models/avatar_config.dart';
import '../widgets/responsive_app_shell.dart';
import 'screens/chat/widgets/avatar.dart';
import 'models/profile.dart';
import 'services/supabase.dart';
import 'services/social_connections.dart';
import 'widgets/follow_button.dart';

class FollowersFollowingScreen extends StatefulWidget {
  const FollowersFollowingScreen({
    super.key,
    required this.userId,
    this.initialTab = 0,
    required this.onOpenProfile,
  });

  final String userId;
  final int initialTab;
  final void Function(String userId) onOpenProfile;

  @override
  State<FollowersFollowingScreen> createState() =>
      _FollowersFollowingScreenState();
}

class _FollowersFollowingScreenState extends State<FollowersFollowingScreen>
    with SingleTickerProviderStateMixin {
  static const int _pageSize = 30;

  late final TabController _tabs;
  final FocusNode _listFocusNode = FocusNode(debugLabel: 'follow-list');
  final _scrollControllers = <int, ScrollController>{};

  List<Profile> _followers = <Profile>[];
  List<Profile> _following = <Profile>[];
  List<Map<String, dynamic>> _incomingRequests = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _outgoingRequests = <Map<String, dynamic>>[];
  bool _loadingFollowers = false;
  bool _loadingFollowing = false;
  bool _loadingIncoming = false;
  bool _loadingOutgoing = false;
  bool _followersHasMore = true;
  bool _followingHasMore = true;
  bool _incomingHasMore = true;
  bool _outgoingHasMore = true;
  int _followersOffset = 0;
  int _followingOffset = 0;
  int _incomingOffset = 0;
  int _outgoingOffset = 0;
  int _followersCount = 0;
  int _followingCount = 0;
  int _incomingCount = 0;
  int _outgoingCount = 0;
  String? _followersError;
  String? _followingError;
  String? _incomingError;
  String? _outgoingError;
  String _followersSearchQuery = '';
  String _followingSearchQuery = '';
  String _incomingSearchQuery = '';
  String _outgoingSearchQuery = '';
  Timer? _followersSearchDebounce;
  Timer? _followingSearchDebounce;
  Timer? _incomingSearchDebounce;
  Timer? _outgoingSearchDebounce;
  String? _currentUserId;
  int _keyboardIndex = 0;
  int _activePane = 0;
  bool _isOwnProfile = false;
  Map<String, FollowStateInfo> _followStates = <String, FollowStateInfo>{};

  @override
  void initState() {
    super.initState();
    _isOwnProfile = Supa.currentUser?.id == widget.userId;
    _tabs = TabController(
      length: _isOwnProfile ? 4 : 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, _isOwnProfile ? 3 : 1),
    );
    _activePane = widget.initialTab;
    _currentUserId = Supa.currentUser?.id;
    _tabs.addListener(_onTabChanged);
    unawaited(_loadInitialData());
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTabChanged);
    _tabs.dispose();
    _listFocusNode.dispose();
    _followersSearchDebounce?.cancel();
    _followingSearchDebounce?.cancel();
    for (final controller in _scrollControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _onTabChanged() {
    if (!_tabs.indexIsChanging) {
      _activePane = _tabs.index;
      _getScrollController(_activePane);
      _maybeLoadMore(_activePane);
    }
  }

  ScrollController _getScrollController(int tabIndex) {
    return _scrollControllers.putIfAbsent(tabIndex, () {
      final controller = ScrollController();
      controller.addListener(() {
        if (controller.hasClients &&
            controller.position.pixels >=
                controller.position.maxScrollExtent - 200) {
          _maybeLoadMore(tabIndex);
        }
      });
      return controller;
    });
  }

  Future<void> _loadInitialData() async {
    await Future.wait([
      _loadFollowers(reset: true),
      _loadFollowing(reset: true),
      _loadCounts(),
      if (_isOwnProfile) _loadIncomingRequests(reset: true),
      if (_isOwnProfile) _loadOutgoingRequests(reset: true),
    ]);
  }

  Future<void> _loadCounts() async {
    try {
      final counts = await Future.wait([
        Supa.getFollowersCount(widget.userId),
        Supa.getFollowingCount(widget.userId),
      ]);
      if (!mounted) return;
      setState(() {
        if (counts[0].isOk) _followersCount = counts[0].value;
        if (counts[1].isOk) _followingCount = counts[1].value;
      });
    } catch (_) {
      // Counts are cosmetic; the lists remain usable.
    }
  }

  Future<void> _loadFollowers({bool reset = false}) async {
    if (_loadingFollowers) return;
    if (!_followersHasMore && !reset) return;
    if (mounted) {
      setState(() {
        _loadingFollowers = true;
        _followersError = null;
      });
    }
    try {
      final result = await Supa.getFollowers(
        widget.userId,
        limit: _pageSize,
        offset: reset ? 0 : _followersOffset,
        search: _followersSearchQuery.isEmpty ? null : _followersSearchQuery,
      );
      if (!mounted) return;
      final list = result.valueOrNull;
      if (list == null) {
        setState(() {
          if (reset) {
            _followers = <Profile>[];
            _followersOffset = 0;
          }
          _followersHasMore = false;
          _loadingFollowers = false;
          _followersError = "We couldn't load followers right now.";
        });
        return;
      }
      setState(() {
        if (reset) {
          _followers = list;
          _followersOffset = list.length;
        } else {
          _followers.addAll(list);
          _followersOffset += list.length;
        }
        _followersHasMore = list.length >= _pageSize;
        _loadingFollowers = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (reset) {
          _followers = <Profile>[];
          _followersOffset = 0;
        }
        _followersHasMore = false;
        _loadingFollowers = false;
        _followersError = "We couldn't load followers right now.";
      });
    }
    unawaited(_refreshFollowStates());
  }

  /// One batched lookup for the visible page instead of one query per tile.
  Future<void> _refreshFollowStates() async {
    if (_currentUserId == null) return;
    final ids = <String>{
      ..._followers.map((profile) => profile.id),
      ..._following.map((profile) => profile.id),
    }..remove(_currentUserId);
    if (ids.isEmpty) return;
    final states = await SocialConnections.getFollowStates(widget.userId, ids.toList());
    if (!mounted) return;
    setState(() => _followStates = states);
  }

  void _onFollowChanged(int tabIndex, String userId, FollowState before,
      FollowState after) {
    // Only the current user's own "Following" count is affected by a toggle.
    if (!_isOwnProfile || tabIndex != 1) return;
    if (before == FollowState.following && after != FollowState.following) {
      setState(() => _followingCount = _followingCount > 0 ? _followingCount - 1 : 0);
    } else if (before != FollowState.following && after == FollowState.following) {
      setState(() => _followingCount += 1);
    }
  }

  Future<void> _loadFollowing({bool reset = false}) async {
    if (_loadingFollowing) return;
    if (!_followingHasMore && !reset) return;
    if (mounted) {
      setState(() {
        _loadingFollowing = true;
        _followingError = null;
      });
    }
    try {
      final result = await Supa.getFollowing(
        widget.userId,
        limit: _pageSize,
        offset: reset ? 0 : _followingOffset,
        search: _followingSearchQuery.isEmpty ? null : _followingSearchQuery,
      );
      if (!mounted) return;
      final list = result.valueOrNull;
      if (list == null) {
        setState(() {
          if (reset) {
            _following = <Profile>[];
            _followingOffset = 0;
          }
          _followingHasMore = false;
          _loadingFollowing = false;
          _followingError = "We couldn't load following right now.";
        });
        return;
      }
      setState(() {
        if (reset) {
          _following = list;
          _followingOffset = list.length;
        } else {
          _following.addAll(list);
          _followingOffset += list.length;
        }
        _followingHasMore = list.length >= _pageSize;
        _loadingFollowing = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (reset) {
          _following = <Profile>[];
          _followingOffset = 0;
        }
        _followingHasMore = false;
        _loadingFollowing = false;
        _followingError = "We couldn't load following right now.";
      });
    }
    unawaited(_refreshFollowStates());
  }

  Future<void> _loadIncomingRequests({bool reset = false}) async {
    if (!_isOwnProfile) return;
    if (_loadingIncoming) return;
    if (!_incomingHasMore && !reset) return;
    if (mounted) {
      setState(() {
        _loadingIncoming = true;
        _incomingError = null;
      });
    }
    try {
      final result = await Supa.getIncomingFollowRequests(
        limit: _pageSize,
        offset: reset ? 0 : _incomingOffset,
        search: _incomingSearchQuery.isEmpty ? null : _incomingSearchQuery,
      );
      if (!mounted) return;
      final list = result.valueOrNull;
      if (list == null) {
        setState(() {
          if (reset) {
            _incomingRequests = <Map<String, dynamic>>[];
            _incomingOffset = 0;
          }
          _incomingHasMore = false;
          _loadingIncoming = false;
          _incomingError = "We couldn't load follow requests right now.";
        });
        return;
      }
      setState(() {
        if (reset) {
          _incomingRequests = list;
          _incomingOffset = list.length;
        } else {
          _incomingRequests.addAll(list);
          _incomingOffset += list.length;
        }
        _incomingHasMore = list.length >= _pageSize;
        _loadingIncoming = false;
        _incomingCount = _incomingRequests.length;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (reset) {
          _incomingRequests = <Map<String, dynamic>>[];
          _incomingOffset = 0;
        }
        _incomingHasMore = false;
        _loadingIncoming = false;
        _incomingError = "We couldn't load follow requests right now.";
      });
    }
  }

  Future<void> _loadOutgoingRequests({bool reset = false}) async {
    if (!_isOwnProfile) return;
    if (_loadingOutgoing) return;
    if (!_outgoingHasMore && !reset) return;
    if (mounted) {
      setState(() {
        _loadingOutgoing = true;
        _outgoingError = null;
      });
    }
    try {
      final result = await Supa.getOutgoingFollowRequests(
        limit: _pageSize,
        offset: reset ? 0 : _outgoingOffset,
        search: _outgoingSearchQuery.isEmpty ? null : _outgoingSearchQuery,
      );
      if (!mounted) return;
      final list = result.valueOrNull;
      if (list == null) {
        setState(() {
          if (reset) {
            _outgoingRequests = <Map<String, dynamic>>[];
            _outgoingOffset = 0;
          }
          _outgoingHasMore = false;
          _loadingOutgoing = false;
          _outgoingError = "We couldn't load follow requests right now.";
        });
        return;
      }
      setState(() {
        if (reset) {
          _outgoingRequests = list;
          _outgoingOffset = list.length;
        } else {
          _outgoingRequests.addAll(list);
          _outgoingOffset += list.length;
        }
        _outgoingHasMore = list.length >= _pageSize;
        _loadingOutgoing = false;
        _outgoingCount = _outgoingRequests.length;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (reset) {
          _outgoingRequests = <Map<String, dynamic>>[];
          _outgoingOffset = 0;
        }
        _outgoingHasMore = false;
        _loadingOutgoing = false;
        _outgoingError = "We couldn't load follow requests right now.";
      });
    }
  }

  Future<void> _approveRequest(String requesterId) async {
    try {
      await Supa.approveFollowRequest(requesterId);
      if (!mounted) return;
      unawaited(_loadIncomingRequests(reset: true));
      unawaited(_loadFollowers(reset: true));
      unawaited(_loadCounts());
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Follow request approved'), behavior: SnackBarBehavior.floating),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't approve request. Please try again."), behavior: SnackBarBehavior.floating),
      );
    }
  }

  Future<void> _denyRequest(String requesterId) async {
    try {
      await Supa.denyFollowRequest(requesterId);
      if (!mounted) return;
      unawaited(_loadIncomingRequests(reset: true));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Follow request denied'), behavior: SnackBarBehavior.floating),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't deny request. Please try again."), behavior: SnackBarBehavior.floating),
      );
    }
  }

  Future<void> _cancelRequest(String targetId) async {
    try {
      await Supa.cancelFollowRequest(targetId);
      if (!mounted) return;
      unawaited(_loadOutgoingRequests(reset: true));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Follow request cancelled'), behavior: SnackBarBehavior.floating),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't cancel request. Please try again."), behavior: SnackBarBehavior.floating),
      );
    }
  }

  void _maybeLoadMore(int tabIndex) {
    if (tabIndex == 0) {
      unawaited(_loadFollowers());
    } else if (tabIndex == 1) {
      unawaited(_loadFollowing());
    } else if (tabIndex == 2 && _isOwnProfile) {
      unawaited(_loadIncomingRequests());
    } else if (tabIndex == 3 && _isOwnProfile) {
      unawaited(_loadOutgoingRequests());
    }
  }

  void _onSearchChanged(int tabIndex, String value) {
    final query = value.trim();
    if (tabIndex == 0) {
      _followersSearchDebounce?.cancel();
      _followersSearchDebounce = Timer(const Duration(milliseconds: 300), () {
        if (!mounted) return;
        setState(() => _followersSearchQuery = query);
        unawaited(_loadFollowers(reset: true));
      });
    } else if (tabIndex == 1) {
      _followingSearchDebounce?.cancel();
      _followingSearchDebounce = Timer(const Duration(milliseconds: 300), () {
        if (!mounted) return;
        setState(() => _followingSearchQuery = query);
        unawaited(_loadFollowing(reset: true));
      });
    } else if (tabIndex == 2 && _isOwnProfile) {
      _incomingSearchDebounce?.cancel();
      _incomingSearchDebounce = Timer(const Duration(milliseconds: 300), () {
        if (!mounted) return;
        setState(() => _incomingSearchQuery = query);
        unawaited(_loadIncomingRequests(reset: true));
      });
    } else if (tabIndex == 3 && _isOwnProfile) {
      _outgoingSearchDebounce?.cancel();
      _outgoingSearchDebounce = Timer(const Duration(milliseconds: 300), () {
        if (!mounted) return;
        setState(() => _outgoingSearchQuery = query);
        unawaited(_loadOutgoingRequests(reset: true));
      });
    }
  }

  Future<void> _onRefresh(int tabIndex) async {
    if (tabIndex == 0) {
      await _loadFollowers(reset: true);
    } else if (tabIndex == 1) {
      await _loadFollowing(reset: true);
    } else if (tabIndex == 2 && _isOwnProfile) {
      await _loadIncomingRequests(reset: true);
    } else if (tabIndex == 3 && _isOwnProfile) {
      await _loadOutgoingRequests(reset: true);
    }
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (Navigator.of(context).canPop()) Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    final list = _activePane == 0 ? _followers : _following;
    if (list.isEmpty) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
        event.logicalKey == LogicalKeyboardKey.arrowUp) {
      final step =
          event.logicalKey == LogicalKeyboardKey.arrowDown ? 1 : -1;
      setState(() {
        _keyboardIndex = (_keyboardIndex + step).clamp(0, list.length - 1);
      });
      _getScrollController(_activePane).animateTo(
        (_keyboardIndex * 72).clamp(
          0.0,
          _getScrollController(_activePane).position.maxScrollExtent,
        ).toDouble(),
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
      );
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (_keyboardIndex < list.length) {
        widget.onOpenProfile(list[_keyboardIndex].id);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveAppShell(
      title: 'Followers & Following',
      subtitle: 'People connected to this profile',
      navIndex: 0,
      showBottomNavigation: false,
      leading: IconButton(
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
        onPressed: () => Navigator.of(context).pop(),
      ),
      body: Focus(
        focusNode: _listFocusNode,
        onKeyEvent: _onKeyEvent,
        child: LayoutBuilder(builder: (context, constraints) {
          if (constraints.maxWidth >= app_colors.desktopBreakpoint) {
            if (_isOwnProfile) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _buildPane(0, showHeader: true)),
                  VerticalDivider(
                    width: 1,
                    color: app_colors.border.withValues(alpha: 0.4),
                  ),
                  Expanded(child: _buildPane(1, showHeader: true)),
                  VerticalDivider(
                    width: 1,
                    color: app_colors.border.withValues(alpha: 0.4),
                  ),
                  Expanded(child: _buildPane(2, showHeader: true)),
                  VerticalDivider(
                    width: 1,
                    color: app_colors.border.withValues(alpha: 0.4),
                  ),
                  Expanded(child: _buildPane(3, showHeader: true)),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _buildPane(0, showHeader: true)),
                VerticalDivider(
                  width: 1,
                  color: app_colors.border.withValues(alpha: 0.4),
                ),
                Expanded(child: _buildPane(1, showHeader: true)),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildTabBar(),
              Expanded(
                child: TabBarView(
                  controller: _tabs,
                  children: [
                    _buildPane(0, showHeader: false),
                    _buildPane(1, showHeader: false),
                    if (_isOwnProfile) _buildPane(2, showHeader: false),
                    if (_isOwnProfile) _buildPane(3, showHeader: false),
                  ],
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  Widget _buildTabBar() {
    final tabs = <Tab>[
      Tab(text: 'Followers   ${_fmtCount(_followersCount)}'),
      Tab(text: 'Following   ${_fmtCount(_followingCount)}'),
    ];
    if (_isOwnProfile) {
      tabs.add(Tab(text: 'Requests   ${_fmtCount(_incomingCount)}'));
      tabs.add(Tab(text: 'Sent   ${_fmtCount(_outgoingCount)}'));
    }
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: app_colors.border.withValues(alpha: 0.35),
          ),
        ),
      ),
      child: TabBar(
        controller: _tabs,
        labelColor: app_colors.volt,
        unselectedLabelColor: app_colors.muted,
        indicatorColor: app_colors.volt,
        indicatorWeight: 2.5,
        labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        unselectedLabelStyle:
            const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        tabs: tabs,
      ),
    );
  }

  Widget _buildPane(int tabIndex, {required bool showHeader}) {
    final isFollowers = tabIndex == 0;
    final isFollowing = tabIndex == 1;
    final isIncoming = tabIndex == 2 && _isOwnProfile;
    final isOutgoing = tabIndex == 3 && _isOwnProfile;

    final profiles = isFollowers ? _followers : (isFollowing ? _following : <Profile>[]);
    final incoming = isIncoming ? _incomingRequests : <Map<String, dynamic>>[];
    final outgoing = isOutgoing ? _outgoingRequests : <Map<String, dynamic>>[];

    final loading = isFollowers
        ? _loadingFollowers
        : (isFollowing ? _loadingFollowing : (isIncoming ? _loadingIncoming : _loadingOutgoing));
    final hasMore = isFollowers
        ? _followersHasMore
        : (isFollowing ? _followingHasMore : (isIncoming ? _incomingHasMore : _outgoingHasMore));
    final query = isFollowers
        ? _followersSearchQuery
        : (isFollowing ? _followingSearchQuery : (isIncoming ? _incomingSearchQuery : _outgoingSearchQuery));
    final count = isFollowers
        ? _followersCount
        : (isFollowing ? _followingCount : (isIncoming ? _incomingCount : _outgoingCount));
    final error = isFollowers
        ? _followersError
        : (isFollowing ? _followingError : (isIncoming ? _incomingError : _outgoingError));
    final controller = _getScrollController(tabIndex);
    final isEmpty = (isFollowers || isFollowing)
        ? profiles.isEmpty && !loading && error == null
        : (isIncoming ? incoming.isEmpty : outgoing.isEmpty) && !loading && error == null;
    final showSkeleton = (isFollowers || isFollowing)
        ? profiles.isEmpty && loading
        : (isIncoming ? incoming.isEmpty : outgoing.isEmpty) && loading;

    return Focus(
      onFocusChange: (hasFocus) {
        if (hasFocus) _activePane = tabIndex;
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showHeader)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
              child: Row(
                children: [
                  Icon(
                    isFollowers
                        ? Icons.people_outline_rounded
                        : (isFollowing
                            ? Icons.how_to_reg_outlined
                            : (isIncoming
                                ? Icons.person_add_alt_1_outlined
                                : Icons.send_outlined)),
                    size: 18,
                    color: app_colors.volt,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    isFollowers
                        ? 'Followers'
                        : (isFollowing
                            ? 'Following'
                            : (isIncoming ? 'Requests' : 'Sent')),
                    style: const TextStyle(
                      color: app_colors.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _fmtCount(count),
                    style: const TextStyle(
                      color: app_colors.muted,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 10, 0, 8),
            child: _SearchField(
              query: query,
              hintText: isFollowers
                  ? 'Search followers'
                  : (isFollowing
                      ? 'Search following'
                      : (isIncoming ? 'Search requests' : 'Search sent')),
              onChanged: (value) => _onSearchChanged(tabIndex, value),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _onRefresh(tabIndex),
              color: app_colors.volt,
              child: CustomScrollView(
                controller: controller,
                physics: elasticScrollPhysics(context),
                slivers: [
                  if (showSkeleton)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: ListSkeleton(label: 'Loading people'),
                    )
                  else if (error != null && (isFollowers || isFollowing ? profiles.isEmpty : (isIncoming ? incoming.isEmpty : outgoing.isEmpty)))
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: AppErrorState(
                        title: isFollowers
                            ? "We couldn't load followers"
                            : (isFollowing
                                ? "We couldn't load following"
                                : (isIncoming
                                    ? "We couldn't load requests"
                                    : "We couldn't load sent requests")),
                        detail: error,
                        onRetry: () => unawaited(_onRefresh(tabIndex)),
                      ),
                    )
                  else if (isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _EmptyState(
                        tabIndex: tabIndex,
                        hasSearch: query.isNotEmpty,
                        onClearSearch: query.isNotEmpty
                            ? () => _onSearchChanged(tabIndex, '')
                            : null,
                      ),
                    )
                  else
                    SliverList.separated(
                      key: ValueKey('people-list-$tabIndex'),
                      itemCount: (isFollowers || isFollowing ? profiles.length : (isIncoming ? incoming.length : outgoing.length)) + (hasMore ? 1 : 0),
                      separatorBuilder: (_, __) => Divider(
                        height: 1,
                        color: app_colors.border.withValues(alpha: 0.35),
                        indent: 72,
                      ),
                      itemBuilder: (context, index) {
                        if (isFollowers || isFollowing) {
                          if (index >= profiles.length) {
                            return _LoadingMoreIndicator(loading: loading);
                          }
                          final profile = profiles[index];
                          return _FollowListTile(
                            key: ValueKey(profile.id),
                            profile: profile,
                            isCurrentUser: profile.id == _currentUserId,
                            highlighted: index == _keyboardIndex && _activePane == tabIndex,
                            state: _followStates[profile.id],
                            onFollowChanged: (before, after) => _onFollowChanged(
                                tabIndex, profile.id, before, after),
                            onTap: () => widget.onOpenProfile(profile.id),
                          );
                        } else if (isIncoming) {
                          if (index >= incoming.length) {
                            return _LoadingMoreIndicator(loading: loading);
                          }
                          final req = incoming[index];
                          return _IncomingRequestTile(
                            key: ValueKey(req['requester_id']),
                            requesterId: req['requester_id'] as String,
                            username: req['username'] as String,
                            displayName: req['display_name'] as String?,
                            avatarUrl: req['avatar_url'] as String?,
                            avatarConfig: req['avatar_config'] == null
                                ? null
                                : AvatarConfig.fromStorage(
                                    req['avatar_config']),
                            onApprove: () =>
                                _approveRequest(req['requester_id'] as String),
                            onDeny: () => _denyRequest(req['requester_id'] as String),
                          );
                        } else {
                          if (index >= outgoing.length) {
                            return _LoadingMoreIndicator(loading: loading);
                          }
                          final req = outgoing[index];
                          return _OutgoingRequestTile(
                            key: ValueKey(req['target_id']),
                            targetId: req['target_id'] as String,
                            username: req['username'] as String,
                            displayName: req['display_name'] as String?,
                            avatarUrl: req['avatar_url'] as String?,
                            avatarConfig: req['avatar_config'] == null
                                ? null
                                : AvatarConfig.fromStorage(
                                    req['avatar_config']),
                            onCancel: () =>
                                _cancelRequest(req['target_id'] as String),
                          );
                        }
                      },
                    ),
                  if (!isEmpty && !showSkeleton && hasMore)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Center(
                          child: loading ? const BroSpinner(size: 22) : const SizedBox.shrink(),
                        ),
                      ),
                    )
                  else if (!isEmpty && !showSkeleton && (isFollowers || isFollowing ? profiles.isNotEmpty : (isIncoming ? incoming.isNotEmpty : outgoing.isNotEmpty)))
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Text(
                            "You've seen everyone",
                            style: const TextStyle(
                              color: app_colors.muted,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _fmtCount(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
    return '$n';
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.query,
    required this.hintText,
    required this.onChanged,
  });

  final String query;
  final String hintText;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      onChanged: onChanged,
      decoration: InputDecoration(
        hintText: hintText,
        hintStyle: const TextStyle(color: app_colors.muted, fontSize: 14),
        prefixIcon: const Icon(
          Icons.search_rounded,
          color: app_colors.muted,
          size: 20,
        ),
        suffixIcon: query.isNotEmpty
            ? IconButton(
                tooltip: 'Clear search',
                icon: const Icon(
                  Icons.clear_rounded,
                  color: app_colors.muted,
                  size: 20,
                ),
                onPressed: () => onChanged(''),
              )
            : null,
        filled: true,
        fillColor: app_colors.surface,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: app_colors.volt, width: 1.5),
        ),
      ),
      style: const TextStyle(color: app_colors.text, fontSize: 14),
      textInputAction: TextInputAction.search,
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.tabIndex,
    required this.hasSearch,
    this.onClearSearch,
  });

  final int tabIndex;
  final bool hasSearch;
  final VoidCallback? onClearSearch;

  @override
  Widget build(BuildContext context) {
    final label = tabIndex == 0
        ? 'followers'
        : (tabIndex == 1 ? 'following' : (tabIndex == 2 ? 'requests' : 'sent requests'));
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              tabIndex == 0
                  ? Icons.people_outline_rounded
                  : (tabIndex == 1
                      ? Icons.person_add_outlined
                      : (tabIndex == 2
                          ? Icons.person_add_alt_1_outlined
                          : Icons.send_outlined)),
              size: 56,
              color: app_colors.muted.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 16),
            Text(
              hasSearch ? 'No $label found' : 'No $label yet',
              style: const TextStyle(
                color: app_colors.text,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              hasSearch
                  ? 'Try a different search term'
                  : 'When someone connects with this profile, they appear here',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: app_colors.muted,
                fontSize: 14,
                height: 1.5,
              ),
            ),
            if (hasSearch && onClearSearch != null) ...[
              const SizedBox(height: 16),
              TextButton.icon(
                onPressed: onClearSearch,
                icon: const Icon(Icons.clear_rounded, size: 18),
                label: const Text('Clear search'),
                style: TextButton.styleFrom(foregroundColor: app_colors.volt),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LoadingMoreIndicator extends StatelessWidget {
  const _LoadingMoreIndicator({required this.loading});

  final bool loading;

  @override
  Widget build(BuildContext context) {
    if (!loading) return const SizedBox.shrink();
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Center(child: BroSpinner(size: 22)),
    );
  }
}

class _FollowListTile extends StatelessWidget {
  const _FollowListTile({
    super.key,
    required this.profile,
    required this.isCurrentUser,
    required this.highlighted,
    required this.onTap,
    this.state,
    this.onFollowChanged,
  });

  final Profile profile;
  final bool isCurrentUser;
  final bool highlighted;
  final VoidCallback onTap;
  final FollowStateInfo? state;
  final void Function(FollowState before, FollowState after)? onFollowChanged;

  String? _badgeFor(FollowStateInfo? info) {
    if (info == null) return null;
    return relationshipBadge(
      state: info.state,
      followsOwner: info.followsOwner,
    );
  }

  @override
  Widget build(BuildContext context) {
    final badge = _badgeFor(state);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: highlighted
            ? app_colors.volt.withValues(alpha: 0.05)
            : Colors.transparent,
      ),
      child: InkWell(
        onTap: onTap,
        hoverColor: app_colors.volt.withValues(alpha: 0.05),
        focusColor: app_colors.volt.withValues(alpha: 0.08),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Avatar(
                name: profile.peerInitial,
                url: profile.avatarUrl,
                digitalConfig: profile.avatarConfig,
                size: 44,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      profile.label,
                      style: const TextStyle(
                        color: app_colors.text,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '@${profile.username}',
                            style: const TextStyle(
                              color: app_colors.muted,
                              fontSize: 12,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (badge != null) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: app_colors.volt.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              badge,
                              style: const TextStyle(
                                color: app_colors.volt,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isCurrentUser)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: app_colors.muted.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'You',
                    style: TextStyle(
                      color: app_colors.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
              else
                FollowButton(
                  userId: profile.id,
                  initialState: state?.state ?? FollowState.unknown,
                  followsYou: state?.followsOwner ?? false,
                  loadIfUnknown: false,
                  onChanged: onFollowChanged,
                  compact: true,
                ),
            ],
          ),
        ),
      ),
    );
  }
}


class _IncomingRequestTile extends StatelessWidget {
  const _IncomingRequestTile({
    super.key,
    required this.requesterId,
    required this.username,
    required this.displayName,
    required this.avatarUrl,
    this.avatarConfig,
    required this.onApprove,
    required this.onDeny,
  });

  final String requesterId;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final AvatarConfig? avatarConfig;
  final VoidCallback onApprove;
  final VoidCallback onDeny;

  String get label {
    final name = displayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final user = username.trim();
    return user.isNotEmpty ? user : 'User';
  }

  String get peerInitial {
    final name = label;
    return name.isNotEmpty ? name.trim()[0].toUpperCase() : '?';
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: app_colors.volt.withValues(alpha: 0.05),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Avatar(
              name: peerInitial,
              url: avatarUrl,
              digitalConfig: avatarConfig,
              size: 44,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      color: app_colors.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '@$username wants to follow you',
                    style: const TextStyle(
                      color: app_colors.muted,
                      fontSize: 12,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton(
                  onPressed: onDeny,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                    side: BorderSide(
                      color: Theme.of(context).colorScheme.error,
                      width: 1.2,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    minimumSize: const Size(80, 32),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text('Deny'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: onApprove,
                  style: FilledButton.styleFrom(
                    backgroundColor: app_colors.volt,
                    foregroundColor: app_colors.P.darkOnAccent,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    minimumSize: const Size(80, 32),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text('Approve'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _OutgoingRequestTile extends StatelessWidget {
  const _OutgoingRequestTile({
    super.key,
    required this.targetId,
    required this.username,
    required this.displayName,
    required this.avatarUrl,
    this.avatarConfig,
    required this.onCancel,
  });

  final String targetId;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final AvatarConfig? avatarConfig;
  final VoidCallback onCancel;

  String get label {
    final name = displayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final user = username.trim();
    return user.isNotEmpty ? user : 'User';
  }

  String get peerInitial {
    final name = label;
    return name.isNotEmpty ? name.trim()[0].toUpperCase() : '?';
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: app_colors.surface.withValues(alpha: 0.5),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Avatar(
              name: peerInitial,
              url: avatarUrl,
              digitalConfig: avatarConfig,
              size: 44,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      color: app_colors.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Requested to follow @$username',
                    style: const TextStyle(
                      color: app_colors.muted,
                      fontSize: 12,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: onCancel,
              style: OutlinedButton.styleFrom(
                foregroundColor: app_colors.muted,
                side: const BorderSide(color: app_colors.muted, width: 1.2),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                minimumSize: const Size(80, 32),
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }
}


