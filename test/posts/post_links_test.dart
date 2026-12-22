import 'package:bro_chat/posts/widgets/post_link_text.dart';
import 'package:bro_chat/services/posts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const id = '123e4567-e89b-12d3-a456-426614174000';

  group('PostsApi.shareLink / parsePostLink', () {
    test('generates a stable web post URL', () {
      expect(PostsApi.shareLink(id), contains('/app/posts/$id'));
      expect(PostsApi.parsePostLink(PostsApi.shareLink(id)), id);
    });

    test('parses custom deep links and app paths', () {
      expect(PostsApi.parsePostLink('io.bro.chat://post/$id'), id);
      expect(PostsApi.parsePostLink('/posts/$id'), id);
      expect(PostsApi.parsePostLink('/post/$id'), id);
    });

    test('rejects foreign hosts and malformed ids', () {
      expect(PostsApi.parsePostLink('https://evil.example/app/posts/$id'),
          isNull);
      expect(PostsApi.parsePostLink('https://bro.omixsystems.store/app/posts/nope'),
          isNull);
      expect(PostsApi.parsePostLink(''), isNull);
    });
  });

  group('extractPostLinkSpans', () {
    test('finds a BRO post link inside chat message text', () {
      final text = 'Hey check this ${PostsApi.shareLink(id)} cool!';
      final spans = extractPostLinkSpans(text);
      expect(spans.length, 1);
      expect(spans.first.postId, id);
      expect(
          text.substring(spans.first.start, spans.first.end),
          PostsApi.shareLink(id));
    });

    test('strips trailing punctuation from a link', () {
      final link = PostsApi.shareLink(id);
      final spans = extractPostLinkSpans('Look: $link.');
      expect(spans.single.postId, id);
      expect(spans.single.end - spans.single.start, link.length);
    });

    test('ignores foreign links', () {
      expect(
          extractPostLinkSpans('https://example.com/posts/$id'), isEmpty);
    });
  });
}
