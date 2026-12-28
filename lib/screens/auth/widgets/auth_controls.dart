import 'package:flutter/material.dart';

import '../../../theme/app_text.dart';
import '../../../theme/bro_visual.dart';
import '../../../ui/states.dart' show BroSpinner;

/// Shared controls for the auth surfaces (login / get started / confirmation).
const _errorColor = Color(0xFFFF8D8D);

/// Full-width volt pill CTA with proper disabled + loading behavior.
///
/// Built on [ElevatedButton] so keyboard activation, focus rings and
/// accessibility semantics come for free.
class AuthPrimaryButton extends StatelessWidget {
  const AuthPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.height = 54,
    this.broVisual = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final double height;
  final bool broVisual;

  @override
  Widget build(BuildContext context) {
    final radius = broVisual ? BroSpacing.md : height / 2;
    final enabled = onPressed != null && !loading;
    return Container(
      width: double.infinity,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: enabled && !broVisual
            ? [
                BoxShadow(
                  color: Theme.of(context)
                      .colorScheme
                      .primary
                      .withValues(alpha: 0.32),
                  blurRadius: 22,
                  spreadRadius: 1,
                ),
              ]
            : const [],
      ),
      child: ElevatedButton(
        onPressed: enabled ? onPressed : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: Theme.of(context).colorScheme.primary,
          foregroundColor: Theme.of(context).colorScheme.onPrimary,
          disabledBackgroundColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.65),
          disabledForegroundColor: Theme.of(context).colorScheme.onPrimary,
          shape: broVisual
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(radius),
              )
            : const StadiumBorder(),
          elevation: 0,
          padding: EdgeInsets.zero,
        ),
        child: loading
            ? Semantics(
                label: 'Please wait',
                child: BroSpinner(
                  size: 22,
                  strokeWidth: 2.5,
                  color: Theme.of(context).colorScheme.onPrimary,
                ),
              )
            : Text(label, style: AppText.button(Theme.of(context))),
      ),
    );
  }
}

/// Segmented Sign In / Create Account toggle.
class AuthModeToggle extends StatelessWidget {
  const AuthModeToggle({
    super.key,
    required this.isSignUp,
    required this.onChanged,
    this.enabled = true,
    this.broVisual = false,
  });

  final bool isSignUp;
  final ValueChanged<bool> onChanged;
  final bool enabled;
  final bool broVisual;

  @override
  Widget build(BuildContext context) {
    const options = [('Sign In', false), ('Create Account', true)];
    return Container(
      padding: EdgeInsets.all(broVisual ? BroSpacing.xs : 4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(broVisual ? BroSpacing.xl : 40),
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
      child: Row(
        children: [
          for (final (label, value) in options)
            Expanded(
              child: Semantics(
                button: true,
                selected: isSignUp == value,
                label: label,
                child: InkWell(
                  onTap: enabled ? () => onChanged(value) : null,
                  borderRadius: BorderRadius.circular(broVisual ? BroSpacing.lg : 36),
                  focusColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.18),
                  hoverColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.06),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    padding: EdgeInsets.symmetric(vertical: broVisual ? 16 : 12),
                    decoration: BoxDecoration(
                      color: isSignUp == value
                          ? Theme.of(context).colorScheme.primary
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(broVisual ? BroSpacing.lg : 36),
                      boxShadow: isSignUp == value && !broVisual
                          ? [
                              BoxShadow(
                                color:
                                    Theme.of(context).colorScheme.primary.withValues(alpha: 0.3),
                                blurRadius: 16,
                              ),
                            ]
                          : null,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: isSignUp == value
                            ? Theme.of(context).colorScheme.onPrimary
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A small, reusable banner that announces form-level errors to screen readers
/// via [Semantics] with a [liveRegion] marker.  Used by the auth forms after a
/// failed submit so assistive tech can read the summary without scrolling.
class AuthErrorSummary extends StatelessWidget {
  const AuthErrorSummary({
    super.key,
    required this.message,
  });

  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: 'Form error',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.error.withValues(alpha: 0.10),
          border: Border.all(color: Theme.of(context).colorScheme.error.withValues(alpha: 0.35)),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, color: Theme.of(context).colorScheme.error, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 13,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pill-shaped auth input matching the Electric Street design system.
///
/// Adds autofill hints, inline error + helper text and proper focus
/// semantics over the previous private field widget.
class AuthTextField extends StatefulWidget {
  const AuthTextField({
    super.key,
    required this.controller,
    required this.label,
    required this.prefix,
    required this.placeholder,
    this.obscureText = false,
    this.keyboardType,
    this.suffix,
    this.suffixColor,
    this.isGuideTarget = false,
    this.onFocus,
    this.textInputAction,
    this.onSubmitted,
    this.autofillHints = const [],
    this.errorText,
    this.helperText,
    this.textCapitalization = TextCapitalization.none,
    this.autocorrect = false,
    this.broVisual = false,
  });

  final TextEditingController controller;
  final String label;
  final IconData prefix;
  final String placeholder;
  final bool obscureText;
  final TextInputType? keyboardType;
  final IconData? suffix;
  final Color? suffixColor;
  final bool isGuideTarget;
  final VoidCallback? onFocus;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final Iterable<String> autofillHints;
  final String? errorText;
  final String? helperText;
  final TextCapitalization textCapitalization;
  final bool autocorrect;
  final bool broVisual;

  @override
  State<AuthTextField> createState() => _AuthTextFieldState();
}

class _AuthTextFieldState extends State<AuthTextField> {
  late bool _obscured = widget.obscureText;

  @override
  void didUpdateWidget(covariant AuthTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.obscureText != widget.obscureText) {
      _obscured = widget.obscureText;
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasError = widget.errorText != null;
    final highlight = widget.isGuideTarget || hasError;
    final accent = hasError ? _errorColor : Theme.of(context).colorScheme.primary;

    // Build a semantic label that includes the field label and error state.
    // Screen readers will announce the label + error when the field focuses.
    final semanticLabel =
        hasError ? '${widget.label}. Error: ${widget.errorText}' : widget.label;

    return Semantics(
      // Associate the label with the input and announce errors when they
      // change so assistive tech hears the problem immediately.
      container: true,
      label: semanticLabel,
      textField: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              widget.label.toUpperCase(),
              style: AppText.fieldLabel(Theme.of(context)),
            ),
          ),
          Container(
            height: widget.broVisual ? 56 : 54,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(widget.broVisual ? BroSpacing.lg : 28),
              border: Border.all(
                color: highlight ? accent : Theme.of(context).colorScheme.outline,
                width: highlight ? 1.5 : 1,
              ),
              boxShadow: highlight
                  ? [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.12),
                        blurRadius: 16,
                      ),
                    ]
                  : null,
            ),
            clipBehavior: Clip.antiAlias,
            child: TextField(
              controller: widget.controller,
              obscureText: _obscured,
              keyboardType: widget.keyboardType,
              textInputAction: widget.textInputAction,
              onSubmitted: widget.onSubmitted,
              onTap: widget.onFocus,
              autofillHints: widget.autofillHints,
              textCapitalization: widget.textCapitalization,
              autocorrect: widget.autocorrect,
              enableSuggestions: false,
              style: widget.broVisual
                  ? BroType.body(Theme.of(context)).copyWith(
                      color: Theme.of(context).colorScheme.onSurface,
                    )
                  : TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontSize: 15,
                    ),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: widget.broVisual
                    ? const EdgeInsets.symmetric(
                        horizontal: BroSpacing.lg,
                        vertical: BroSpacing.sm,
                      )
                    : const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                prefixIcon:
                    Icon(widget.prefix, color: Theme.of(context).colorScheme.onSurfaceVariant, size: 20),
                prefixIconConstraints:
                    const BoxConstraints(minWidth: 48, minHeight: 48),
                hintText: widget.placeholder,
                hintStyle:
                    TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.6)),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(widget.broVisual ? BroSpacing.lg : 28),
                  borderSide: BorderSide(color: accent, width: 1.5),
                ),
                // We render inline error/helper text below manually for design
                // control, so disable the built-in ones.
                errorText: null,
                helperText: null,
                suffixIconConstraints:
                    const BoxConstraints(minWidth: 48, minHeight: 48),
                suffixIcon: widget.obscureText
                    ? IconButton(
                        icon: Icon(
                          _obscured
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          size: 20,
                        ),
                        tooltip: _obscured ? 'Show password' : 'Hide password',
                        onPressed: () => setState(() => _obscured = !_obscured),
                      )
                    : (widget.suffix != null
                        ? Icon(widget.suffix,
                            color: widget.suffixColor ?? Theme.of(context).colorScheme.onSurfaceVariant,
                            size: 20)
                        : null),
              ),
            ),
          ),
          // Render inline error or helper text below the field for design control.
          if (hasError) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text(
                widget.errorText!,
                style: const TextStyle(fontSize: 12, color: _errorColor),
              ),
            ),
          ] else if (widget.helperText != null) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text(
                widget.helperText!,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Soft success/info banner for auth flows (e.g. "reset link sent").
class AuthNoticeBanner extends StatelessWidget {
  const AuthNoticeBanner({
    super.key,
    required this.message,
    this.icon = Icons.mark_email_read_outlined,
    this.action,
  });

  final String message;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.tertiary.withValues(alpha: 0.10),
        border: Border.all(color: Theme.of(context).colorScheme.tertiary.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.tertiary, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
          if (action != null) ...[
            const SizedBox(width: 8),
            action!,
          ],
        ],
      ),
    );
  }
}
