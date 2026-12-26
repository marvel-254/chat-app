import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../models/post.dart';
import '../navigation/app_destinations.dart';
import '../posts/screens/desktop_posts_screen.dart';
import '../posts/screens/posts_feed_screen.dart';
import '../posts/screens/post_composer_screen.dart';
import '../posts/screens/post_detail_screen.dart';

/// Route seam for BRO Posts.
///
/// Matches the existing `settings_routes.dart` / `notification_routes.dart`
/// pattern so the router in main.dart stays minimal.
///
/// Posts uses index 2 in the unified [AppNav] system. When the Posts route
/// is active, the [ResponsiveAppShell] renders the Posts content without a
/// duplicate bottom navigation bar (the dock still shows but the shell's
/// [navIndex] is set to AppNav.posts so the dock highlights correctly).
abstract final class PostsRoutePaths {
  static const posts = AppNav.postsRoute;
  static const newPost = '/posts/new';
  static const saved = '/posts/saved';

  static String post(String postId) => '/posts/$postId';
  static String editPost(String postId) => '/posts/$postId/edit';
}

/// The Posts branch root and its relative child routes preserve Android back.
GoRoute buildPostsRoute() => GoRoute(
  path: PostsRoutePaths.posts,
  builder: (_, __) => const PostsShell(),
  routes: [
    GoRoute(path: 'new', builder: (_, state) => PostComposerScreen(
      initialSource: state.uri.queryParameters['source'])),
    GoRoute(path: 'saved', builder: (_, __) => const PostsShell(initialTab: PostsInitialTab.saved)),
    GoRoute(path: ':postId', builder: (_, state) => PostDetailScreen(
      key: ValueKey(state.pathParameters['postId']),
      postId: state.pathParameters['postId']!,
      initialPost: state.extra is BroPost ? state.extra as BroPost : null), routes: [
        GoRoute(path: 'edit', builder: (_, state) {
          final post = state.extra is BroPost ? state.extra as BroPost : null;
          return PostComposerScreen(editPost: post,
            key: ValueKey('edit-${state.pathParameters['postId']}'));
        }),
      ]),
  ],
);

List<RouteBase> buildPostsRoutes() => [
  buildPostsRoute(),
  GoRoute(path: '/post/:postId', redirect: (_, state) => '/posts/${state.pathParameters['postId']}'),
];