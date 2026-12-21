import 'package:go_router/go_router.dart';

import '../posts/screens/desktop_posts_screen.dart';
import '../posts/screens/post_composer_screen.dart';
import '../posts/screens/post_detail_screen.dart';

/// Route seam for BRO Posts. Matches the existing `settings_routes.dart` /
/// `notification_routes.dart` pattern so the router in main.dart stays minimal.
abstract final class PostsRoutePaths {
  static const posts = '/posts';
  static const newPost = '/posts/new';

  static String post(String postId) => '/posts/$postId';
}

List<RouteBase> buildPostsRoutes() => [
      GoRoute(
        path: PostsRoutePaths.posts,
        builder: (_, __) => const PostsShell(),
      ),
      GoRoute(
        path: PostsRoutePaths.newPost,
        builder: (_, state) => PostComposerScreen(
          initialSource: state.uri.queryParameters['source'],
        ),
      ),
      GoRoute(
        path: '/posts/:postId',
        builder: (_, state) =>
            PostDetailScreen(postId: state.pathParameters['postId']!),
      ),
    ];
