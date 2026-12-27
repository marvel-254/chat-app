import 'package:bro_chat/models/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PostComment accepts the RPC author field names', () {
    final comment = PostComment.fromJson({
      'id': 'comment-1',
      'post_id': 'post-1',
      'user_id': 'user-1',
      'content': 'Hello',
      'created_at': '2027-01-01T00:00:00Z',
      'author_username': 'alice',
      'author_display_name': 'Alice',
      'author_avatar_url': 'https://example.test/alice.png',
    });

    expect(comment.username, 'alice');
    expect(comment.displayName, 'Alice');
    expect(comment.avatarUrl, 'https://example.test/alice.png');
    expect(comment.authorLabel, 'Alice');
  });

  test('PostComment keeps direct table profile keys working', () {
    final comment = PostComment.fromJson({
      'id': 'comment-1',
      'post_id': 'post-1',
      'user_id': 'user-1',
      'content': 'Hello',
      'created_at': '2027-01-01T00:00:00Z',
      'username': 'alice',
      'display_name': 'Alice',
      'avatar_url': 'alice.png',
    });

    expect(comment.username, 'alice');
    expect(comment.displayName, 'Alice');
    expect(comment.avatarUrl, 'alice.png');
  });
}
