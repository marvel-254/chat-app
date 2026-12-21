import 'package:flutter/material.dart';

import '../theme/app_colors.dart' as app_colors;
import 'motion.dart';

/// Shared interactive primitives used across Bro.
///
/// Every component reads the current [ThemeData] instead of hardcoding the
/// dark palette, so light mode, high contrast and the user's accent/radius
/// preferences apply automatically. Nothing here introduces a second design
/// system — these are thin wrappers over Material components plus the app's
/// motion tokens.
class BroComponents {
  BroComponents._();

  /// Consistent rounded container for list/sheet surfaces.
  static RoundedRectangleBorder surfaceShape(
    BuildContext context, {
    double? radius,
    double? borderWidth,
    Color? borderColor,
  }) {
    final r = radius ?? app_colors.componentRadius(context);
    final scheme = Theme.of(context).colorScheme;
    final highContrast = Theme.of(context).brightness == Brightness.dark &&
        MediaQuery.maybeOf(context)?.highContrast == true;
    return RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(r),
      side: borderWidth != null
          ? BorderSide(color: borderColor ?? scheme.outlineVariant, width: borderWidth)
          : (highContrast
              ? BorderSide(color: scheme.outline, width: 1.5)
              : BorderSide.none),
    );
  }

  /// Text style for muted secondary copy.
  ///
  /// Uses [TextTheme.bodySmall] when the theme has one (so the user's text
  /// scale and font scale are respected) and falls back to a theme-derived
  /// style otherwise.
  static TextStyle secondary(ThemeData theme, {double? fontSize}) {
    final base = theme.textTheme.bodySmall ??
        theme.textTheme.bodyMedium ??
        const TextStyle();
    return base.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontSize: fontSize ?? base.fontSize ?? 12,
      fontWeight: FontWeight.w400,
      height: base.height ?? 1.4,
    );
  }

  /// Text style for primary labels.
  static TextStyle primary(
    ThemeData theme, {
    FontWeight? weight,
    double? fontSize,
  }) {
    final base = theme.textTheme.bodyMedium ?? const TextStyle();
    return base.copyWith(
      color: theme.colorScheme.onSurface,
      fontWeight: weight ?? FontWeight.w600,
      fontSize: fontSize ?? base.fontSize ?? 14,
    );
  }

  /// Standard pressable tile with consistent padding and press feedback.
  ///
  /// Wraps the child in [PressScale] when [onTap] is provided. Use
  /// [semanticsLabel] for a clearer screen-reader label.
  static Widget tile({
    required BuildContext context,
    required Widget child,
    required VoidCallback? onTap,
    EdgeInsetsGeometry padding = const EdgeInsets.symmetric(
      horizontal: 16,
      vertical: 12,
    ),
    String? semanticsLabel,
  }) {
    Widget content = Padding(padding: padding, child: child);
    if (onTap != null) {
      content = PressScale(onTap: onTap, child: content);
      if (semanticsLabel != null) {
        content = Semantics(label: semanticsLabel, child: content);
      }
    }
    return content;
  }

  /// Consistent search input styling.
  static InputDecoration searchDecoration(
    BuildContext context, {
    required String hint,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final radius = app_colors.componentRadius(context) - 2;
    return InputDecoration(
      hintText: hint,
      hintStyle: BroComponents.secondary(Theme.of(context))
          .copyWith(color: scheme.onSurfaceVariant),
      prefixIcon: const Icon(Icons.search_rounded),
      suffixIcon: null,
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius),
        borderSide: BorderSide(color: scheme.primary, width: 1.5),
      ),
    );
  }

  /// Consistent button label style for the lime accent.
  static TextStyle buttonLabel(ThemeData theme, {double fontSize = 15}) {
    return TextStyle(
      color: theme.colorScheme.onPrimary,
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.15,
    );
  }

  /// Consistent destructive button styling.
  static Widget destructiveButton({
    required VoidCallback? onPressed,
    required String label,
    IconData? icon,
  }) {
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: Colors.red,
        foregroundColor: Colors.white,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18),
            const SizedBox(width: 6),
          ],
          Text(label),
        ],
      ),
    );
  }

  /// Consistent section header for settings/sheets: small uppercase-ish label.
  static Widget sectionLabel(
    BuildContext context,
    String text, {
    VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    final style = theme.textTheme.titleSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.2,
      fontSize: 12,
    );
    return Padding(
      padding: const EdgeInsets.only(left: 4, top: 8, bottom: 8),
      child: onTap == null
          ? Text(text, style: style)
          : InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Text(text, style: style),
              ),
            ),
    );
  }
}