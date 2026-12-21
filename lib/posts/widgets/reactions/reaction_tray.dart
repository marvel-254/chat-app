import 'package:flutter/material.dart';

import '../../../models/post.dart';
import '../../posts_theme.dart';
import 'emoji_effects.dart';
import 'emoji_reactions.dart';

/// Opens the long-press reaction tray as an overlay above [anchor].
///
/// Returns the selected emoji, or null when dismissed (tap outside / back).
/// The overlay is a fixed row of the six reaction emoji; hovering (or sliding
/// a finger) scales the emoji under the pointer, releasing selects.
Future<String?> showReactionTray({
  required BuildContext context,
  required Rect anchor,
  String? selected,
}) {
  return showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss reactions',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 140),
    pageBuilder: (ctx, _, __) {
      // Tray floats just above the anchor, centered on it.
      final width = kPostReactionEmojis.length * 54.0 + 20.0;
      final left = (anchor.center.dx - width / 2).clamp(8.0, 420.0 - width);
      final top = (anchor.top - 78).clamp(8.0, double.infinity);
      return Positioned(
        left: left,
        top: top,
        child: _TrayPopover(
          selected: selected,
          onPick: (emoji) => Navigator.of(ctx).pop(emoji),
        ),
      );
    },
  );
}

class _TrayPopover extends StatefulWidget {
  const _TrayPopover({this.selected, required this.onPick});

  final String? selected;
  final void Function(String emoji) onPick;

  @override
  State<_TrayPopover> createState() => _TrayPopoverState();
}

class _TrayPopoverState extends State<_TrayPopover> {
  String? _hovered;

  @override
  Widget build(BuildContext context) {
    final accent = PostsTokens.accent(context);
    return Material(
      color: PostsTokens.surface(context),
      elevation: 10,
      borderRadius: BorderRadius.circular(PostsTokens.railRadius),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(PostsTokens.railRadius),
          border: Border.all(color: PostsTokens.hairline(context)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final emoji in kPostReactionEmojis)
              _TrayItem(
                emoji: emoji,
                hovered: _hovered == emoji,
                selected: widget.selected == emoji,
                accent: accent,
                onHover: (h) => setState(() => _hovered = h ? emoji : null),
                onPick: () => widget.onPick(emoji),
              ),
          ],
        ),
      ),
    );
  }
}

class _TrayItem extends StatelessWidget {
  const _TrayItem({
    required this.emoji,
    required this.hovered,
    required this.selected,
    required this.accent,
    required this.onHover,
    required this.onPick,
  });

  final String emoji;
  final bool hovered;
  final bool selected;
  final Color accent;
  final ValueChanged<bool> onHover;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: reactionLabel(emoji),
      child: MouseRegion(
        onEnter: (_) => onHover(true),
        onExit: (_) => onHover(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPick,
          child: AnimatedScale(
            scale: hovered ? 1.22 : 1.0,
            duration: const Duration(milliseconds: 90),
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: hovered
                    ? accent.withValues(alpha: 0.12)
                    : selected
                        ? accent.withValues(alpha: 0.08)
                        : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Center(
                child: animatedReaction(
                  emoji: emoji,
                  child: () => ReactionEmoji(emoji: emoji, size: 26),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
