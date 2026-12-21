import 'package:flutter/material.dart';

import '../../../models/post.dart';
import '../../../ui/motion.dart';
import '../../posts_theme.dart';
import 'emoji_effects.dart';
import 'emoji_reactions.dart';

/// The animated reaction selector: a compact row of emoji with staggered
/// pop-in, hover previews (desktop) and tap-to-select. Tapping an already
/// selected emoji removes the reaction.
class ReactionSelector extends StatefulWidget {
  const ReactionSelector({
    super.key,
    required this.onSelected,
    this.selected,
    this.compact = false,
  });

  final void Function(String emoji) onSelected;
  final String? selected;
  final bool compact;

  @override
  State<ReactionSelector> createState() => _ReactionSelectorState();
}

class _ReactionSelectorState extends State<ReactionSelector> {
  String? _hovered;

  @override
  Widget build(BuildContext context) {
    final accent = PostsTokens.accent(context);
    final itemSize = widget.compact ? 34.0 : 42.0;
    final emojiSize = widget.compact ? 19.0 : 24.0;

    return Material(
      color: PostsTokens.surface(context),
      elevation: 6,
      borderRadius: BorderRadius.circular(PostsTokens.railRadius),
      child: Container(
        padding: EdgeInsets.all(widget.compact ? 4 : 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(PostsTokens.railRadius),
          border: Border.all(color: PostsTokens.hairline(context)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final emoji in kPostReactionEmojis) ...[
              ReactionOption(
                emoji: emoji,
                size: itemSize,
                emojiSize: emojiSize,
                selected: widget.selected == emoji,
                hovered: _hovered == emoji,
                accent: accent,
                onTap: () => widget.onSelected(emoji),
                onHover: (h) {
                  if (_hovered == (h ? emoji : null)) return;
                  setState(() => _hovered = h ? emoji : null);
                },
              ),
              if (emoji != kPostReactionEmojis.last) const SizedBox(width: 2),
            ],
          ],
        ),
      ),
    );
  }
}

class ReactionOption extends StatelessWidget {
  const ReactionOption({
    super.key,
    required this.emoji,
    required this.size,
    required this.emojiSize,
    required this.selected,
    required this.hovered,
    required this.accent,
    required this.onTap,
    required this.onHover,
  });

  final String emoji;
  final double size;
  final double emojiSize;
  final bool selected;
  final bool hovered;
  final Color accent;
  final VoidCallback onTap;
  final ValueChanged<bool> onHover;

  @override
  Widget build(BuildContext context) {
    final child = Semantics(
      button: true,
      selected: selected,
      label: reactionLabel(emoji),
      child: SizedBox(
        width: size,
        height: size,
        child: Center(
          child: animatedReaction(
            emoji: emoji,
            child: () => ReactionEmoji(emoji: emoji, size: emojiSize),
          ),
        ),
      ),
    );

    return FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowFocusHighlight: (h) => onHover(h),
      onShowHoverHighlight: (h) => onHover(h),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            onTap();
            return null;
          },
        ),
      },
      child: MouseRegion(
        onEnter: (_) => onHover(true),
        onExit: (_) => onHover(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: MotionTokens.micro),
            curve: Curves.easeOut,
            decoration: BoxDecoration(
              color: selected
                  ? accent.withValues(alpha: 0.16)
                  : hovered
                      ? PostsTokens.surface(context).withValues(alpha: 0.6)
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected
                    ? accent.withValues(alpha: 0.5)
                    : hovered
                        ? PostsTokens.hairline(context)
                        : Colors.transparent,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
