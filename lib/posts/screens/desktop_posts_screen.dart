import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../models/post.dart';
import '../../models/profile.dart';
import '../../navigation/app_destinations.dart';
import '../../services/connection_monitor.dart';
import '../../services/posts.dart';
import '../../services/supabase.dart';
import '../../ui/errors.dart';
import '../../ui/states.dart';
import '../../widgets/responsive_app_shell.dart';
import '../../screens/chat/widgets/avatar.dart';
import '../posts_theme.dart';
import 'posts_feed_screen.dart';

/// Desktop (>=1024) Posts layout: navigation rail + feed + discovery rail.
///
/// Reuses [PostsFeedScreen]'s list rendering by composing it inside the feed
/// column and loading the discovery rail from the same Supabase backend
/// (`Supa.getFriendSuggestions` + `PostsApi.fetchTrending`). No mock data.
class DesktopPostsScreen extends StatefulWidget {
  const DesktopPostsScreen({super.key, this.initialTab = PostsInitialTab.feed});

  final PostsInitialTab initialTab;

  @override
  State<DesktopPostsScreen> createState() => _DesktopPostsScreenState();
}

class _DesktopPostsScreenState extends State<DesktopPostsScreen> {
  List<FriendSuggestion> _suggestions = const [];
  List<BroPost> _trending = const [];
  bool _loadingDiscovery = true;
  Object? _discoveryError;
  final Set<String> _followBusy = {};
  final Set<String> _followed = {};

  @override
  void initState() {
    super.initState();
    _loadDiscovery();
  }

  Future<void> _loadDiscovery() async {
    setState(() {
      _loadingDiscovery = true;
      _discoveryError = null;
    });
    try {
      final results = await Future.wait([
        _safeFriends(),
        _safeTrending(),
      ]);
      if (!mounted) return;
      setState(() {
        _suggestions = results[0] as List<FriendSuggestion>;
        _trending = results[1] as List<BroPost>;
        _loadingDiscovery = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _discoveryError = e;
        _loadingDiscovery = false;
      });
    }
  }

  Future<List<FriendSuggestion>> _safeFriends() async {
    try {
      return await Supa.getFriendSuggestions();
    } catch (_) {
      return const <FriendSuggestion>[];
    }
  }

  Future<List<BroPost>> _safeTrending() async {
    try {
      return await PostsApi.fetchTrending(limit: 6);
    } catch (_) {
      return const <BroPost>[];
    }
  }

  Future<void> _toggleFollow(FriendSuggestion s) async {
    if (_followBusy.contains(s.userId)) return;
    if (!ConnectionMonitor.isOnline.value) return;
    final next = !(s.isFollowing || _followed.contains(s.userId));
    setState(() {
      _followBusy.add(s.userId);
      if (next) _followed.add(s.userId);
    });
    try {
      await Supa.setFollowing(s.userId, next);
      if (!mounted) return;
      setState(() {
        _suggestions = [
          for (final item in _suggestions)
            if (item.userId == s.userId) item.withFollowing(next) else item,
        ];
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _followed.remove(s.userId);
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(
                content: Text("Couldn't update follow. Try again."),
                behavior: SnackBarBehavior.floating),
          );
        });
      }
    } finally {
      if (mounted) setState(() => _followBusy.remove(s.userId));
    }
  }

  void _openTrending(BroPost post) {
    context.push('/posts/${post.id}', extra: post);
  }

  @override
  Widget build(BuildContext context) {
    final me = Supa.currentUser?.id;
    return ResponsiveAppShell(
      title: 'Posts',
      subtitle: 'A little closer to your people',
      navIndex: AppNav.posts,
      contentPadding: EdgeInsets.zero,
      contentMaxWidth: double.infinity,
      actions: [
        IconButton(tooltip: 'Saved', onPressed: () => context.push('/posts/saved'), icon: const Icon(Icons.bookmark_border_outlined)),
        IconButton(tooltip: 'Create post', onPressed: () => context.push('/posts/new'), icon: const Icon(Icons.add_circle_outline)),
        if (me != null)
          IconButton(tooltip: 'Profile', onPressed: () => context.push('/profile/$me'), icon: const Icon(Icons.person_outline)),
      ],
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 3,
            child: PostsFeedScreen(initialTab: widget.initialTab, embedded: true),
          ),
          SizedBox(
            width: 340,
            child: _DiscoveryRail(
              suggestions: _suggestions,
              trending: _trending,
              loading: _loadingDiscovery,
              error: _discoveryError,
              followBusy: _followBusy,
              onRetry: _loadDiscovery,
              onToggleFollow: _toggleFollow,
              onOpenTrending: _openTrending,
              onOpenProfile: (uid) => context.push('/profile/$uid'),
            ),
          ),
        ],
      ),
    );
  }
}

class _DiscoveryRail extends StatelessWidget {
  const _DiscoveryRail({
    required this.suggestions,
    required this.trending,
    required this.loading,
    required this.error,
    required this.followBusy,
    required this.onRetry,
    required this.onToggleFollow,
    required this.onOpenTrending,
    required this.onOpenProfile,
  });

  final List<FriendSuggestion> suggestions;
  final List<BroPost> trending;
  final bool loading;
  final Object? error;
  final Set<String> followBusy;
  final VoidCallback onRetry;
  final void Function(FriendSuggestion) onToggleFollow;
  final void Function(BroPost) onOpenTrending;
  final ValueChanged<String> onOpenProfile;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: PostsTokens.surface(context).withValues(alpha: 0.78),
        border: Border(left: BorderSide(color: PostsTokens.hairline(context))),
      ),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Discover',
            style: TextStyle(
              color: PostsTokens.text(context),
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: BroSpinner()),
            )
          else if (error != null)
            AppErrorState(
              title: 'Couldn’t load suggestions',
              detail: friendlyErrorMessage(error, fallback: 'Try again.'),
              onRetry: onRetry,
            )
          else ...[
            _SuggestionList(
              suggestions: suggestions,
              followBusy: followBusy,
              onToggleFollow: onToggleFollow,
              onOpenProfile: onOpenProfile,
            ),
            const SizedBox(height: 24),
            Text(
              'Trending',
              style: TextStyle(
                color: PostsTokens.text(context),
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            _TrendingList(posts: trending, onOpen: onOpenTrending),
          ],
        ],
      ),
    );
  }
}

class _SuggestionList extends StatelessWidget {
  const _SuggestionList({
    required this.suggestions,
    required this.followBusy,
    required this.onToggleFollow,
    required this.onOpenProfile,
  });

  final List<FriendSuggestion> suggestions;
  final Set<String> followBusy;
  final void Function(FriendSuggestion) onToggleFollow;
  final ValueChanged<String> onOpenProfile;

  @override
  Widget build(BuildContext context) {
    if (suggestions.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          'No suggestions right now.',
          style: TextStyle(color: PostsTokens.muted(context), fontSize: 13),
        ),
      );
    }
    return Column(
      children: [
        for (final s in suggestions.take(6))
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: GestureDetector(
              onTap: () => onOpenProfile(s.userId),
              child: Avatar(
                name: s.displayName ?? s.username,
                size: 40,
                url: s.avatarUrl,
                digitalConfig: s.avatarConfig,
              ),
            ),
            onTap: () => onOpenProfile(s.userId),
            title: Text(
              s.displayName ?? s.username,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14),
            ),
            subtitle: Text(
              s.username,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: PostsTokens.muted(context), fontSize: 12),
            ),
            trailing: followBusy.contains(s.userId)
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : TextButton(
                    onPressed: () => onToggleFollow(s),
                    child: Text(s.isFollowing ? 'Following' : 'Follow'),
                  ),
          ),
      ],
    );
  }
}

class _TrendingList extends StatelessWidget {
  const _TrendingList({required this.posts, required this.onOpen});

  final List<BroPost> posts;
  final void Function(BroPost) onOpen;

  @override
  Widget build(BuildContext context) {
    if (posts.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          'Nothing trending yet.',
          style: TextStyle(color: PostsTokens.muted(context), fontSize: 13),
        ),
      );
    }
    return Column(
      children: [
        for (final p in posts.take(4))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: InkWell(
              onTap: () => onOpen(p),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        p.caption?.isNotEmpty == true
                            ? p.caption!
                            : 'Photo by ${p.author.displayName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${p.reactionCount} ♥',
                      style: TextStyle(
                          color: PostsTokens.muted(context), fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Width-responsive root for `/posts`: desktop rail+feed+discovery at
/// >=1024, otherwise the compact feed (which owns its own Scaffold/bottom nav).
class PostsShell extends StatelessWidget {
  const PostsShell({super.key, this.initialTab = PostsInitialTab.feed});

  final PostsInitialTab initialTab;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= 1024) return DesktopPostsScreen(initialTab: initialTab);
    return PostsFeedScreen(initialTab: initialTab);
  }
}
