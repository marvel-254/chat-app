import 'package:bro_chat/models/post.dart';
import 'package:bro_chat/posts/posts_theme.dart';
import 'package:bro_chat/services/posts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('post model polish', () {
    test('media dimensions accept JSON double values', () {
      final media = PostMedia.fromJson({
        'path': 'user/photo.jpg',
        'width': 1080.0,
        'height': 1350.0,
      });

      expect(media.width, 1080);
      expect(media.height, 1350);
    });

    test('aggregate counts accept strings and clamp invalid negative values', () {
      final post = BroPost.fromJson({
        'id': 'p1',
        'user_id': 'u1',
        'author_username': 'alice',
        'created_at': '2026-12-01T00:00:00Z',
        'updated_at': '2026-12-01T00:00:00Z',
        'reaction_count': '4',
        'comment_count': -2,
        'reaction_breakdown': {'❤️': '3', '🔥': -1},
      });

      expect(post.reactionCount, 4);
      expect(post.commentCount, 0);
      expect(post.reactionBreakdown['❤️'], 3);
      expect(post.reactionBreakdown['🔥'], 0);
    });

    test('post copyWith preserves identity metadata and savedAt', () {
      final savedAt = DateTime.utc(2026, 12, 1);
      final author = const PostAuthor(id: 'u1', username: 'alice');
      final media = const [PostMedia(path: 'u1/photo.jpg')];
      final post = BroPost(
        id: 'p1',
        userId: 'u1',
        author: author,
        media: media,
        caption: 'Before',
        createdAt: DateTime.utc(2026, 11, 1),
        updatedAt: DateTime.utc(2026, 11, 1),
        savedAt: savedAt,
      );

      final updated = post.copyWith(caption: 'After', reactionCount: 2);
      expect(updated.author, same(author));
      expect(updated.media, same(media));
      expect(updated.savedAt, savedAt);
      expect(updated.caption, 'After');

      final cleared = updated.copyWith(clearCaption: true, clearSavedAt: true);
      expect(cleared.caption, isNull);
      expect(cleared.savedAt, isNull);
    });

    test('comment copyWith retains reply context during reactions', () {
      final comment = PostComment(
        id: 'c1',
        postId: 'p1',
        userId: 'u2',
        content: 'Reply',
        createdAt: DateTime.utc(2026, 12, 1),
        parentId: 'c0',
        replyToUserId: 'u1',
        replyToUsername: 'alice',
        replyToContent: 'Parent',
      );

      final reacted = comment.copyWith(myReaction: '❤️', reactionCount: 1);
      expect(reacted.replyToUserId, 'u1');
      expect(reacted.replyToUsername, 'alice');
      expect(reacted.replyToContent, 'Parent');
      expect(reacted.myReaction, '❤️');
    });
  });

  group('upload cancellation', () {
    test('cancellation is idempotent and rejects subsequent work', () {
      final controller = StorageRetryController();
      expect(controller.isCancelled, isFalse);
      controller.cancel();
      controller.cancel();

      expect(controller.isCancelled, isTrue);
      expect(() => controller.throwIfCancelled(), throwsStateError);
    });
  });

  group('postTimeAgo boundaries', () {
    final now = DateTime.utc(2026, 12, 26, 12);

    test('does not render zero minutes for a partial minute', () {
      expect(postTimeAgo(now.subtract(const Duration(seconds: 45)), now), '1m');
      expect(postTimeAgo(now.subtract(const Duration(seconds: 59)), now), '1m');
    });

    test('does not render zero years near the year boundary', () {
      expect(
        postTimeAgo(now.subtract(const Duration(days: 360)), now),
        '12mo',
      );
      expect(
        postTimeAgo(now.subtract(const Duration(days: 365)), now),
        '1y',
      );
    });

    test('clamps future timestamps to now', () {
      expect(postTimeAgo(now.add(const Duration(hours: 2)), now), 'now');
    });
  });
}
