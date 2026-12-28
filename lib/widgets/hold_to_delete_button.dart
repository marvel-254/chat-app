import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/motion.dart';

/// A deliberate destructive action that requires a sustained press.
///
/// Pointer input must be held for [duration]. Keyboard and assistive-technology
/// activation use the same confirmation path, so the control remains usable
/// without a pointer. The progress indicator is functional feedback rather
/// than decoration; reduced-motion users still get the safety delay.
class HoldToDeleteButton extends StatefulWidget {
  const HoldToDeleteButton({
    super.key,
    required this.onConfirm,
    this.label = 'Hold to delete',
    this.semanticsLabel,
    this.holdingLabel = 'Keep holding…',
    this.busyLabel = 'Deleting…',
    this.duration = const Duration(milliseconds: 900),
    this.enabled = true,
    this.width = 184,
    this.height = 44,
    this.onError,
  });

  final FutureOr<void> Function() onConfirm;
  final String label;
  final String? semanticsLabel;
  final String holdingLabel;
  final String busyLabel;
  final Duration duration;
  final bool enabled;
  final double width;
  final double height;
  final ValueChanged<Object>? onError;

  @override
  State<HoldToDeleteButton> createState() => _HoldToDeleteButtonState();
}

class _HoldToDeleteButtonState extends State<HoldToDeleteButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress;
  bool _holding = false;
  bool _busy = false;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(vsync: this, duration: widget.duration)
      ..addListener(_onProgressChanged);
  }

  @override
  void dispose() {
    _progress.removeListener(_onProgressChanged);
    _progress.dispose();
    super.dispose();
  }

  void _onProgressChanged() {
    debugPrint('HOLD progress value=${_progress.value} holding=$_holding busy=$_busy');
    if (!mounted || _busy || _progress.value < 1) return;
    _progress.stop();
    _confirm();
  }

  void _haptic(Future<void> Function() feedback) {
    if (reduceMotionOf(context)) return;
    try {
      // Haptics are optional feedback and must never prevent the hold action.
      unawaited(feedback().catchError((_) {}));
    } catch (_) {
      // Some platforms and widget tests do not implement the haptic channel.
    }
  }

  void _start() {
    debugPrint('HOLD start holding=$_holding busy=$_busy value=${_progress.value}');
    if (!widget.enabled || _busy || _holding) return;
    setState(() => _holding = true);
    _haptic(HapticFeedback.selectionClick);
    _progress.forward(from: 0);
  }

  void _cancel() {
    debugPrint('HOLD cancel holding=$_holding busy=$_busy value=${_progress.value}');
    if (_busy || !_holding) return;
    setState(() => _holding = false);
    _progress.stop();
    _progress.value = 0;
  }

  void _release() {
    debugPrint('HOLD release holding=$_holding busy=$_busy value=${_progress.value}');
    if (_busy || !_holding) return;
    if (_progress.value >= 1) {
      _confirm();
    } else {
      _cancel();
    }
  }

  Future<void> _confirm() async {
    debugPrint('HOLD confirm holding=$_holding busy=$_busy value=${_progress.value}');
    if (!widget.enabled || _busy) return;
    setState(() {
      _busy = true;
      _holding = false;
    });
    _progress.stop();
    _haptic(HapticFeedback.mediumImpact);
    try {
      await widget.onConfirm();
    } catch (error) {
      if (widget.onError != null) {
        widget.onError!.call(error);
      } else {
        debugPrint('Hold-to-confirm action failed: $error');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _progress.value = 0;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final content = Semantics(
      button: true,
      focusable: widget.enabled,
      enabled: widget.enabled,
      label: widget.semanticsLabel ?? widget.label,
      onTap: widget.enabled ? _confirm : null,
      child: FocusableActionDetector(
        mouseCursor: widget.enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onShowFocusHighlight: (focused) {
          if (!mounted || focused == _focused) return;
          setState(() => _focused = focused);
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _confirm();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: widget.enabled ? (_) => _start() : null,
          onTapUp: widget.enabled ? (_) => _release() : null,
          onTapCancel: widget.enabled ? _cancel : null,
          onHorizontalDragStart: widget.enabled ? (_) => _cancel() : null,
          onVerticalDragStart: widget.enabled ? (_) => _cancel() : null,
          child: AnimatedBuilder(
            animation: _progress,
            builder: (context, _) {
              final progress = _progress.value.clamp(0.0, 1.0).toDouble();
              final label = _busy
                  ? widget.busyLabel
                  : _holding && progress > 0.12
                      ? widget.holdingLabel
                      : widget.label;
              return Tooltip(
                message: widget.semanticsLabel ?? widget.label,
                child: SizedBox(
                  width: widget.width,
                  height: widget.height,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: scheme.error.withValues(
                              alpha: 0.08 + progress * 0.20,
                            ),
                            border: Border.all(
                              color: _focused
                                  ? scheme.error
                                  : scheme.error.withValues(
                                      alpha: 0.34 + progress * 0.42,
                                    ),
                              width: _focused ? 2 : 1,
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: progress,
                            heightFactor: 1,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: scheme.error.withValues(alpha: 0.16),
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_busy)
                                SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: scheme.error,
                                  ),
                                )
                              else
                                Icon(
                                  Icons.delete_outline,
                                  size: 18,
                                  color: scheme.error,
                                ),
                              const SizedBox(width: 7),
                              Flexible(
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: scheme.error,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 3,
                            backgroundColor: Colors.transparent,
                            color: scheme.error,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    return Listener(
      onPointerDown: (_) {
        debugPrint('HOLD pointer down');
        _start();
      },
      child: content,
    );
  }
}

/// Shows a destructive confirmation whose affirmative action requires a hold.
///
/// The dialog returns `true` only after the hold completes. Callers can then
/// perform their existing asynchronous backend operation without changing its
/// error handling or navigation behavior.
Future<bool?> showHoldToDeleteConfirmation(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Delete',
  String cancelLabel = 'Cancel',
}) {
  return showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(cancelLabel),
        ),
        HoldToDeleteButton(
          label: confirmLabel,
          semanticsLabel: 'Hold to $confirmLabel',
          onConfirm: () => Navigator.of(dialogContext).pop(true),
        ),
      ],
    ),
  );
}
