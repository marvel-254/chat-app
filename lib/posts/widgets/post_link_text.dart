import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../services/posts.dart';
import '../posts_theme.dart';

/// Pure extraction of BRO post links from message text.
/// Returns the (start, end, postId) span of each recognised link.
@immutable
class PostLinkSpan {
  const PostLinkSpan(this.start, this.end, this.postId);

  final int start;
  final int end;
  final String postId;
}

/// Detects BRO share links (`https://bro.omixsystems.store/app/posts/<uuid>`),
/// custom deep links (`io.bro.chat://post/<uuid>`) and `/posts/<uuid>` paths,
/// ignoring any foreign host. Pure and unit-testable.
List<PostLinkSpan> extractPostLinkSpans(String text) {
  final spans = <PostLinkSpan>[];
  final pattern = RegExp(
    r'(?:https?://[^\s]+|io\.bro\.chat://post/[^\s]+|/posts/[0-9a-fA-F-]{36})',
  );
  for (final match in pattern.allMatches(text)) {
    final raw = match.group(0);
    if (raw == null) continue;
    final clean = raw.replaceFirst(RegExp(r'[.,!?;:)\]]+$'), '');
    final postId = PostsApi.parsePostLink(clean);
    if (postId == null) continue;
    spans.add(PostLinkSpan(match.start, match.start + clean.length, postId));
  }
  return spans;
}

/// Message text with tappable BRO post links that open the post detail screen
/// (RLS still decides whether the post is visible to the recipient).
class PostLinkMessage extends StatelessWidget {
  const PostLinkMessage({
    super.key,
    required this.text,
    required this.color,
    this.fontSize = 15,
    this.onOpenPost,
  });

  final String text;
  final Color color;
  final double fontSize;
  final void Function(String postId)? onOpenPost;

  @override
  Widget build(BuildContext context) {
    void open(String postId) {
      if (onOpenPost != null) {
        onOpenPost!(postId);
      } else {
        context.push('/posts/$postId');
      }
    }

    final spans = extractPostLinkSpans(text);
    if (spans.isEmpty) {
      return Text(text,
          style: TextStyle(fontSize: fontSize, height: 1.3, color: color));
    }
    final accent = PostsTokens.accent(context);
    final children = <Widget>[];
    var cursor = 0;
    for (final span in spans) {
      if (span.start > cursor) {
        children.add(Text(text.substring(cursor, span.start),
            style: TextStyle(fontSize: fontSize, height: 1.3, color: color)));
      }
      children.add(InkWell(
        onTap: () => open(span.postId),
        child: Text(
          text.substring(span.start, span.end),
          style: TextStyle(
            fontSize: fontSize,
            height: 1.3,
            color: accent,
            decoration: TextDecoration.underline,
          ),
        ),
      ));
      cursor = span.end;
    }
    if (cursor < text.length) {
      children.add(Text(text.substring(cursor),
          style: TextStyle(fontSize: fontSize, height: 1.3, color: color)));
    }
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.start,
      children: children,
    );
  }
}
