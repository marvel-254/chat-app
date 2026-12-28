import 'package:flutter/material.dart';

import '../ui/motion.dart';

/// A search field that gently unfolds as it receives focus or contains a query.
///
/// The controller and focus node remain owned by the caller, which makes this a
/// drop-in replacement for the existing search fields without changing search
/// state or debounce behavior.
class UnrollingSearchField extends StatefulWidget {
  const UnrollingSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.focusNode,
    this.hintText = 'Search…',
    this.onSubmitted,
    this.onClear,
    this.onTapOutside,
    this.autofocus = false,
    this.enabled = true,
    this.loading = false,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String> onChanged;
  final String hintText;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  final VoidCallback? onTapOutside;
  final bool autofocus;
  final bool enabled;
  final bool loading;

  @override
  State<UnrollingSearchField> createState() => _UnrollingSearchFieldState();
}

class _UnrollingSearchFieldState extends State<UnrollingSearchField> {
  late FocusNode _focusNode;
  bool _ownsFocusNode = false;

  @override
  void initState() {
    super.initState();
    _focusNode = widget.focusNode ?? FocusNode();
    _ownsFocusNode = widget.focusNode == null;
    _focusNode.addListener(_onFocusChanged);
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant UnrollingSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode?.removeListener(_onFocusChanged);
      if (_ownsFocusNode) _focusNode.dispose();
      _focusNode = widget.focusNode ?? FocusNode();
      _ownsFocusNode = widget.focusNode == null;
      _focusNode.addListener(_onFocusChanged);
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    widget.controller.removeListener(_onControllerChanged);
    if (_ownsFocusNode) _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    debugPrint('SEARCH focus changed focus=${_focusNode.hasFocus}');
    if (mounted) setState(() {});
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  void _clear() {
    if (widget.onClear != null) {
      widget.onClear!.call();
      return;
    }
    widget.controller.clear();
    widget.onChanged('');
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduced = reduceMotionOf(context);
    final expanded = _focusNode.hasFocus || widget.controller.text.isNotEmpty;
    debugPrint('SEARCH build expanded=$expanded focus=${_focusNode.hasFocus} reduced=$reduced');
    final radius = expanded ? 18.0 : 14.0;

    return AnimatedContainer(
      duration: reduced ? Duration.zero : const Duration(milliseconds: 260),
      curve: reduced ? Curves.linear : Curves.easeOutCubic,
      height: expanded ? 54 : 48,
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: expanded ? 0.82 : 0.58),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: expanded
              ? scheme.primary.withValues(alpha: 0.62)
              : scheme.outline.withValues(alpha: 0.34),
          width: expanded ? 1.4 : 1,
        ),
        boxShadow: expanded
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
                BoxShadow(
                  color: scheme.primary.withValues(alpha: 0.06),
                  blurRadius: 24,
                  spreadRadius: -8,
                ),
              ]
            : const [],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: TextField(
          controller: widget.controller,
          focusNode: _focusNode,
          enabled: widget.enabled,
          autofocus: widget.autofocus,
          onChanged: widget.onChanged,
          onSubmitted: widget.onSubmitted,
          onTap: () {
            debugPrint('SEARCH tap focus=${_focusNode.hasFocus}');
            _focusNode.requestFocus();
            setState(() {});
          },
          onTapOutside: (_) {
            debugPrint('SEARCH outside focus=${_focusNode.hasFocus}');
            if (widget.onTapOutside != null) {
              widget.onTapOutside!.call();
            } else {
              _focusNode.unfocus();
            }
          },
          style: TextStyle(
            color: scheme.onSurface,
            fontSize: 14,
          ),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: widget.hintText,
            hintStyle: TextStyle(
              color: scheme.onSurfaceVariant.withValues(alpha: 0.72),
              fontSize: 14,
            ),
            prefixIcon: AnimatedRotation(
              duration: reduced
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              turns: expanded ? 0.125 : 0,
              child: Icon(
                Icons.search_rounded,
                color: scheme.primary,
                size: 22,
              ),
            ),
            suffixIcon: widget.loading
                ? Padding(
                    padding: const EdgeInsets.all(14),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.primary,
                      ),
                    ),
                  )
                : widget.controller.text.isNotEmpty
                    ? IconButton(
                        icon: Icon(
                          Icons.close_rounded,
                          color: scheme.onSurfaceVariant,
                          size: 20,
                        ),
                        onPressed: _clear,
                        tooltip: 'Clear search',
                      )
                    : null,
            filled: false,
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 13,
            ),
          ),
        ),
      ),
    );
  }
}

/// Reveals search results with a vertical unroll instead of a hard swap.
class SearchUnroll extends StatefulWidget {
  const SearchUnroll({
    super.key,
    required this.expanded,
    required this.child,
    this.duration = const Duration(milliseconds: 280),
    this.onCollapsed,
  });

  final bool expanded;
  final Widget child;
  final Duration duration;
  final VoidCallback? onCollapsed;

  @override
  State<SearchUnroll> createState() => _SearchUnrollState();
}

class _SearchUnrollState extends State<SearchUnroll>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curved;
  bool _collapseCallbackScheduled = false;
  bool? _reduceMotion;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 0,
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _controller.addStatusListener(_onAnimationStatusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Inherited widgets must not be read from initState. Starting the
    // animation here also lets reduced-motion users get an immediate swap.
    final reduced = reduceMotionOf(context);
    if (_reduceMotion == reduced) return;
    _reduceMotion = reduced;
    if (reduced) {
      _controller.stop();
      _controller.value = widget.expanded ? 1 : 0;
    } else if (widget.expanded && _controller.value == 0) {
      _controller.forward(from: 0);
    }
  }

  void _onAnimationStatusChanged(AnimationStatus status) {
    if (status != AnimationStatus.dismissed || widget.expanded) return;
    final callback = widget.onCollapsed;
    if (callback == null || _collapseCallbackScheduled) return;
    _collapseCallbackScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _collapseCallbackScheduled = false;
      if (mounted && !widget.expanded) callback();
    });
  }

  @override
  void didUpdateWidget(covariant SearchUnroll oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expanded == widget.expanded) return;
    if (_reduceMotion == true) {
      _controller.stop();
      _controller.value = widget.expanded ? 1 : 0;
      if (!widget.expanded) _onAnimationStatusChanged(AnimationStatus.dismissed);
    } else if (widget.expanded) {
      _controller.forward(from: 0);
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onAnimationStatusChanged);
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizeTransition(
      sizeFactor: _curved,
      axisAlignment: -1,
      child: widget.child,
    );
  }
}
