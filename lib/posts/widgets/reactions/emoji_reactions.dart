import 'package:flutter/widgets.dart';

import '../../../models/post.dart';

/// Purely presentational emoji glyph. Reactions render as text glyphs so they
/// animate with Flutter widgets (no Lottie/Rive runtime dependency) and stay
/// lightweight on low-end devices.
class ReactionEmoji extends StatelessWidget {
  const ReactionEmoji({
    super.key,
    required this.emoji,
    this.size = 20,
    this.semanticLabel,
  });

  final String emoji;
  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel ?? reactionLabel(emoji),
      excludeSemantics: false,
      child: ExcludeSemantics(
        child: Text(
          emoji,
          style: TextStyle(fontSize: size, height: 1.0),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

/// Human label for a reaction glyph (used by semantics and the summary sheet).
String reactionLabel(String emoji) => switch (emoji) {
      '❤️' => 'Love',
      '😂' => 'Haha',
      '🔥' => 'Fire',
      '😮' => 'Wow',
      '😢' => 'Sad',
      '👏' => 'Clap',
      _ => 'React',
    };

/// Whether a reaction glyph belongs to the BRO reaction set.
bool isPostReaction(String emoji) => kPostReactionEmojis.contains(emoji);
