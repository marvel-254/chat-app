import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart' as app_colors;
import '../theme/app_text.dart';
import 'motion.dart';

/// A one-time contextual nudge that shows the first time a user opens a
/// feature. Appears as a dismissible card at the top of the feature's body.
class FeatureNudge extends StatefulWidget {
  const FeatureNudge({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    required this.onDismiss,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final VoidCallback onDismiss;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  State<FeatureNudge> createState() => _FeatureNudgeState();
}

class _FeatureNudgeState extends State<FeatureNudge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  late final Animation<double> _fade =
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, -0.15),
    end: Offset.zero,
  ).animate(_fade);

  @override
  void initState() {
    super.initState();
    if (reduceMotionOf(context)) {
      _controller.value = 1.0;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _dismiss() {
    _controller.reverse().then((_) {
      if (mounted) widget.onDismiss();
    });
  }

  @override
  Widget build(BuildContext context) {
    return SlideTransition(
      position: _slide,
      child: FadeTransition(
        opacity: _fade,
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: app_colors.P.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: app_colors.P.primary.withValues(alpha: 0.45),
            ),
            boxShadow: [
              BoxShadow(
                color: app_colors.P.bg.withValues(alpha: 0.5),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: app_colors.P.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(widget.icon,
                    color: app_colors.P.primary, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: AppText.body.copyWith(
                        color: app_colors.P.text,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.message,
                      style: AppText.caption
                          .copyWith(color: app_colors.P.muted),
                    ),
                    if (widget.actionLabel != null) ...[
                      const SizedBox(height: 10),
                      PressScale(
                        onTap: () {
                          widget.onAction?.call();
                          _dismiss();
                        },
                        child: TextButton(
                          onPressed: () {
                            widget.onAction?.call();
                            _dismiss();
                          },
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            foregroundColor: app_colors.P.primary,
                          ),
                          child: Text(
                            widget.actionLabel!,
                            style: AppText.button.copyWith(fontSize: 13),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Dismiss',
                icon: const Icon(Icons.close_rounded,
                    color: app_colors.P.muted, size: 18),
                onPressed: _dismiss,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Mixin helper: owns the "has this feature's nudge been shown" lifecycle.
///
/// Usage in a screen State:
/// ```dart
/// class _CirclesScreenState extends State<CirclesScreen> with NudgeHostMixin {
///   @override
///   bool get nudgeFlagSeen => _circlesNudgeSeen;
///   ...
/// }
/// ```
mixin NudgeHostMixin<T extends StatefulWidget> on State<T> {
  bool _nudgeVisible = false;

  /// Whether the nudge card is currently shown.
  bool get nudgeVisible => _nudgeVisible;

  /// Mark the nudge shown and reveal the card. Call from initState after
  /// checking the persisted flag.
  void showNudge() {
    if (!mounted || _nudgeVisible) return;
    setState(() => _nudgeVisible = true);
  }

  /// Hide the nudge card.
  void hideNudge() {
    if (!mounted || !_nudgeVisible) return;
    setState(() => _nudgeVisible = false);
  }

  /// Builds the nudge widget if visible; otherwise a zero-size spacer.
  Widget maybeBuildNudge({
    required IconData icon,
    required String title,
    required String message,
    required Future<void> Function() markSeen,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    if (!_nudgeVisible) return const SizedBox.shrink();
    unawaited(markSeen());
    return FeatureNudge(
      icon: icon,
      title: title,
      message: message,
      actionLabel: actionLabel,
      onAction: onAction,
      onDismiss: hideNudge,
    );
  }
}