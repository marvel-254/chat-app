import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../services/connection_monitor.dart';
import '../../../services/posts.dart';
import '../../../ui/errors.dart';
import '../../../ui/motion.dart';
import '../../../ui/states.dart';
import '../../posts_theme.dart';
import 'emoji_effects.dart';
import 'emoji_reactions.dart';
import 'reaction_burst.dart';
import 'reaction_selector.dart';
import 'reaction_tray.dart';

/// Signature for the reaction API used by [ReactionButton] (injectable for
/// tests). Returns the resolved emoji (null = removed).
typedef ReactionSetter = Future<String?> Function(String postId, String? emoji);

/// The animated reaction button on a post. Manages the full interaction state:
///
///   none → (tap) selector → pick
///   none → (long press) tray → pick
///   selected → tap pill again → remove (with exit)
///   pending → API in flight (spinner); failed → rollback + toast
///   offline → inert with a calm toast
///
/// Emits optimistic updates via [onChanged] so the parent card can update its
/// reaction count without rebuilding the whole feed.
class ReactionButton extends StatefulWidget {
  const ReactionButton({
    super.key,
    required this.postId,
    required this.initial,
    required this.count,
    required this.onChanged,
    this.onSettled,
    this.setReaction,
    this.onOpenSelector,
    this.alwaysShowSelectorOnTap = false,
    this.compact = false,
  });

  final String postId;
  final String? initial;
  final int count;

  /// Called with the optimistic (then reconciled) emoji + count.
  final void Function(String? emoji, int count) onChanged;

  /// Called once the API settles (success or rollback) with the authoritative
  /// emoji + count, so the parent can reconcile without tracking phases.
  final void Function(String? emoji, int count)? onSettled;

  /// Injectable for tests; defaults to [PostsApi.setReaction].
  final ReactionSetter? setReaction;

  /// Called when the selector is opened (used by the media burst host).
  final VoidCallback? onOpenSelector;

  /// When true, a tap always opens the selector even if a reaction is active
  /// (used in the detail view). When false, tapping an active pill removes it.
  final bool alwaysShowSelectorOnTap;
  final bool compact;

  @override
  State<ReactionButton> createState() => ReactionButtonState();
}

enum _ReactionPhase { idle, pending, removing }

/// Public state for [ReactionButton] so hosts (post cards, media double-tap)
/// can imperatively drive a reaction (e.g. double-tap Love) without reaching
/// into private state.
class ReactionButtonState extends State<ReactionButton>
    with SingleTickerProviderStateMixin {
  String? _emoji;
  late int _count;
  _ReactionPhase _phase = _ReactionPhase.idle;
  final GlobalKey _buttonKey = GlobalKey();
  bool _selectorOpen = false;
  bool _disposed = false;
  int _operation = 0;

  AnimationController? _burstController;
  String? _burstEmoji;

  /// Imperatively apply [emoji] (null removes) — used by double-tap Love and
  /// external hosts. No-op if a request is already in flight.
  void forceReact(String? emoji) {
    if (_phase == _ReactionPhase.pending) return;
    _apply(emoji);
  }

  @override
  void initState() {
    super.initState();
    _emoji = widget.initial;
    _count = widget.count;
  }

  @override
  void didUpdateWidget(covariant ReactionButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.postId != widget.postId) {
      // A keyed list normally replaces the card, but detail/embedded hosts can
      // reuse this widget. Invalidate the old request before resetting state.
      _operation++;
      _emoji = widget.initial;
      _count = widget.count;
      _phase = _ReactionPhase.idle;
      _selectorOpen = false;
      _burstController?.dispose();
      _burstController = null;
      _burstEmoji = null;
    } else if (!oldWidget.sameState(widget) &&
        _phase == _ReactionPhase.idle) {
      _emoji = widget.initial;
      _count = widget.count;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _operation++;
    _burstController?.dispose();
    super.dispose();
  }

  bool get _offline => !ConnectionMonitor.isOnline.value;

  void _emit() => widget.onChanged(_emoji, _count);

  /// Optimistically set [emoji] (null removes) and fire the API.
  Future<void> _apply(String? emoji) async {
    if (_offline) {
      _toast("You're offline — reconnect to react.");
      return;
    }
    if (_phase == _ReactionPhase.pending || !mounted || _disposed) return;
    final operation = ++_operation;
    final postId = widget.postId;
    final previous = _emoji;
    final previousCount = _count;

    // Optimistic flip (removal decrements only if the old reaction existed).
    setState(() {
      final hadReaction = previous != null;
      if (emoji == null) {
        _emoji = null;
        if (hadReaction) _count = math.max(0, _count - 1);
      } else {
        final changing = hadReaction && previous != emoji;
        _emoji = emoji;
        _count += changing ? 0 : (hadReaction ? 0 : 1);
      }
      _phase = _ReactionPhase.pending;
    });
    _emit();
    _fireBurst(emoji);

    try {
      final setter = widget.setReaction ?? PostsApi.setReaction;
      final resolved = await setter(postId, emoji);
      if (_disposed || !mounted || operation != _operation ||
          widget.postId != postId) return;
      setState(() {
        _phase = _ReactionPhase.idle;
        // Server truth wins: keep only what the DB confirmed.
        // Null is authoritative removal, not a request to reuse the optimistic
        // emoji. The RPC contract uses null for both add rejection and removal.
        final server = resolved;
        final had = previous != null;
        if (server == null) {
          // Recompute from the pre-request value. In particular, an unexpected
          // null response to an add must not leave an optimistic +1 behind.
          _emoji = null;
          _count = had
              ? math.max(0, previousCount - 1)
              : previousCount;
        } else if (server != _emoji || had) {
          _emoji = server;
          _count = _reconcileCount(previous, server, previousCount);
        }
      });
      _emit();
      widget.onSettled?.call(_emoji, _count);
    } catch (e) {
      if (_disposed || !mounted || operation != _operation ||
          widget.postId != postId) return;
      // Rollback.
      setState(() {
        _emoji = previous;
        _count = previousCount;
        _phase = _ReactionPhase.idle;
      });
      _emit();
      widget.onSettled?.call(_emoji, _count);
      _toast(friendlyErrorMessage(e,
          fallback: "That reaction didn't go through. Try again."));
    }
  }

  /// Recompute the displayed count from server truth after an API call.
  int _reconcileCount(String? hadEmoji, String? serverEmoji, int hadCount) {
    // The RPC returns the resulting emoji, not an absolute aggregate. Preserve
    // the known local transition, including an unexpected null response.
    if (serverEmoji == null) {
      return hadEmoji == null ? hadCount : math.max(0, hadCount - 1);
    }
    return hadEmoji == null ? hadCount + 1 : hadCount;
  }

  void _fireBurst(String? emoji) {
    if (emoji == null) return;
    _burstController?.dispose();
    final controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 720),
    );
    _burstController = controller;
    _burstEmoji = emoji;
    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted && !_disposed) {
        setState(() {});
      }
    });
    controller.forward();
  }

  Future<void> _openSelector({required bool fromLongPress}) async {
    if (_offline) {
      _toast("You're offline — reconnect to react.");
      return;
    }
    if (_selectorOpen) return;
    if (!mounted) return;
    widget.onOpenSelector?.call();
    final box = _buttonKey.currentContext;
    if (box == null) return;
    final renderBox = box.findRenderObject() as RenderBox;
    final rect = renderBox.localToGlobal(Offset.zero) & renderBox.size;

    if (fromLongPress) {
      final picked = await showReactionTray(
        context: context,
        anchor: rect,
        selected: _emoji,
      );
      if (!mounted || _disposed) return;
      if (picked != null) await _apply(picked);
      return;
    }

    setState(() => _selectorOpen = true);
    final picked = await _showSelector(rect);
    if (!mounted || _disposed) return;
    setState(() => _selectorOpen = false);
    if (picked != null) {
      await _apply(widget.alwaysShowSelectorOnTap && picked == _emoji ? null : picked);
    }
  }

  Future<String?> _showSelector(Rect anchorRect) {
    return showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss reaction picker',
      barrierColor: Colors.black.withValues(alpha: 0.35),
      transitionDuration: const Duration(milliseconds: 140),
      pageBuilder: (ctx, _, __) {
        return Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.only(top: 48),
            child: ReactionSelector(
              selected: _emoji,
              compact: widget.compact,
              onSelected: (e) => Navigator.of(ctx).pop(e),
            ),
          ),
        );
      },
    );
  }

  // Tap on the pill: if nothing selected, open selector. If a reaction is
  // active and we are not forced to always show the selector, remove it.
  void _onTap() {
    if (_phase == _ReactionPhase.pending) return;
    if (_emoji == null || widget.alwaysShowSelectorOnTap) {
      unawaited(_openSelector(fromLongPress: false));
    } else {
      unawaited(_apply(null));
    }
  }

  void _onLongPress() {
    if (_offline || _phase == _ReactionPhase.pending) return;
    unawaited(_openSelector(fromLongPress: true));
  }

  void _toast(String message) {
    if (!mounted || _disposed) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      content: Text(message),
      behavior: SnackBarBehavior.floating,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final accent = PostsTokens.accent(context);
    final active = _emoji != null;
    final busy =
        _phase == _ReactionPhase.pending || _phase == _ReactionPhase.removing;

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // The reaction glyph (or a plus icon when none selected).
        Semantics(
          button: true,
          label: active ? 'Change or remove reaction' : 'React to this post',
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: MotionTokens.standard),
            transitionBuilder: (child, anim) =>
                ScaleTransition(scale: anim, child: child),
            child: busy
                ? Padding(
                    key: const ValueKey('busy'),
                    padding: const EdgeInsets.all(4),
                    child: BroSpinner(
                      size: widget.compact ? 16 : 20,
                      color: accent,
                    ),
                  )
                : active
                    ? Padding(
                        key: ValueKey(_emoji),
                        padding: const EdgeInsets.all(3),
                        child: animatedReaction(
                          emoji: _emoji!,
                          heartColor: reactionAccent(context),
                          child: () =>
                              ReactionEmoji(emoji: _emoji!, size: widget.compact ? 18 : 22),
                        ),
                      )
                    : Icon(
                        Icons.add_reaction_outlined,
                        key: const ValueKey('idle'),
                        size: widget.compact ? 20 : 24,
                        color: PostsTokens.muted(context),
                      ),
          ),
        ),
        const SizedBox(height: 2),
        if (!widget.compact)
          Text(
            active ? reactionLabel(_emoji!) : 'React',
            style: TextStyle(
              color: active ? accent : PostsTokens.muted(context),
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
      ],
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowFocusHighlight: (_) {},
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                _onTap();
                return null;
              },
            ),
          },
          child: Tooltip(
            message: active ? 'Tap to remove' : 'React',
            child: PressScale(
              key: _buttonKey,
              onTap: _onTap,
              onLongPress: _onLongPress,
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.compact ? 10 : 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: active
                      ? accent.withValues(alpha: 0.12)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: content,
              ),
            ),
          ),
        ),
        if (_burstController != null && _burstEmoji != null)
          Positioned(
            left: 8,
            top: -22,
            child: SizedBox(
              width: 140,
              height: 140,
              child: ReactionBurst(
                controller: _burstController!,
                emoji: _burstEmoji!,
                count: 3,
              ),
            ),
          ),
      ],
    );
  }
}

/// Equality helper used by didUpdateWidget reconciliation.
extension on ReactionButton {
  bool sameState(ReactionButton other) =>
      initial == other.initial &&
      count == other.count &&
      postId == other.postId;
}
