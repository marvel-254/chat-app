import 'package:flutter/material.dart';

import '../../models/post.dart';
import '../../models/profile.dart';
import '../../services/supabase.dart';
import '../../services/posts.dart';
import '../../ui/errors.dart';
import '../../ui/states.dart';
import '../../screens/chat/widgets/avatar.dart';
import '../posts_theme.dart';
import 'posts_feed_screen.dart';

/// Desktop (>=1024) Posts layout: navigation rail + feed + discovery rail.
///
/// Reuses [PostsFeedScreen]'s list rendering by composing it inside the feed
/// column and loading the discovery rail from the same Supabase backend
/// (`Supa.getFriendSuggestions` + `PostsApi.fetchTrending`). No mock data.
class DesktopPostsScreen extends StatefulWidget {
  const DesktopPostsScreen({super.key});

  @override
  State<DesktopPostsScreen> createState() => _DesktopPostsScreenState();
}

class _DesktopPostsScreenState extends State<DesktopPostsScreen> {
  List<FriendSuggestion> _suggestions = const [];
  List<BroPost> _trending = const [];
  bool _loadingDiscovery = true;
  Object? _discoveryError;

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ---- Left: slim navigation rail --------------------------------
          _Rail(),
          // ---- Center: feed ----------------------------------------------
          const Expanded(
            flex: 3,
            child: PostsFeedScreen(),
          ),
          // ---- Right: discovery rail -------------------------------------
          SizedBox(
            width: 340,
            child: _DiscoveryRail(
              suggestions: _suggestions,
              trending: _trending,
              loading: _loadingDiscovery,
              error: _discoveryError,
              onRetry: _loadDiscovery,
            ),
          ),
        ],
      ),
    );
  }
}

class _Rail extends StatelessWidget {
  const _Rail();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 76,
      decoration: BoxDecoration(
        color: PostsTokens.surface(context),
        border: Border(right: BorderSide(color: PostsTokens.hairline(context))),
      ),
      child: Column(
        children: [
          const SizedBox(height: 24),
          _RailButton(icon: Icons.grid_view_rounded, label: 'Posts'),
          const Spacer(),
          _RailButton(icon: Icons.person_outline, label: 'Profile'),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class _RailButton extends StatelessWidget {
  const _RailButton({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: InkWell(
        onTap: () {},
        child: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: PostsTokens.text(context)),
        ),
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
    required this.onRetry,
  });

  final List<FriendSuggestion> suggestions;
  final List<BroPost> trending;
  final bool loading;
  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: PostsTokens.surface(context),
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
            _SuggestionList(suggestions: suggestions),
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
            _TrendingList(posts: trending),
          ],
        ],
      ),
    );
  }
}

class _SuggestionList extends StatelessWidget {
  const _SuggestionList({required this.suggestions});

  final List<FriendSuggestion> suggestions;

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
            leading: Avatar(
              name: s.displayName ?? s.username,
              size: 40,
              url: s.avatarUrl,
            ),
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
            trailing: TextButton(
              onPressed: () {},
              child: Text(s.isFollowing ? 'Following' : 'Follow'),
            ),
          ),
      ],
    );
  }
}

class _TrendingList extends StatelessWidget {
  const _TrendingList({required this.posts});

  final List<BroPost> posts;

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
      ],
    );
  }
}

/// Width-responsive root for `/posts`: desktop rail+feed+discovery at
/// >=1024, otherwise the compact feed (which owns its own Scaffold/bottom nav).
class PostsShell extends StatelessWidget {
  const PostsShell({super.key});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= 1024) return const DesktopPostsScreen();
    return const PostsFeedScreen();
  }
}
