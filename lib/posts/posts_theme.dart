import 'package:flutter/material.dart';

/// Posts-specific visual tokens, derived from the BRO brand (not a second
/// design system). Component-level spacing/type constants here keep the many
/// post surfaces on one grid.
abstract final class PostsTokens {
  static const double cardRadius = 18;
  static const double railRadius = 14;

  // Spacing
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;

  // Feed layout
  static const double feedMaxWidth = 640;
  static const double detailMaxWidth = 1080;
  static const double carouselAspectTarget = 4 / 5; // portrait-leaning media

  /// The volt/brand accent from the active theme.
  static Color accent(BuildContext context) =>
      Theme.of(context).colorScheme.primary;

  /// Surface colour for cards.
  static Color surface(BuildContext context) =>
      Theme.of(context).colorScheme.surface;

  /// Muted text colour.
  static Color muted(BuildContext context) =>
      Theme.of(context).colorScheme.onSurfaceVariant;

  static Color text(BuildContext context) =>
      Theme.of(context).colorScheme.onSurface;

  /// Hairline border for cards.
  static Color hairline(BuildContext context) =>
      Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.6);
}

/// Compact relative-time label ("just now", "5m", "3h", "2d").
String postTimeAgo(DateTime dt, DateTime now) {
  final delta = now.difference(dt.toLocal());
  if (delta.inSeconds < 45) return 'now';
  if (delta.inMinutes < 60) return '${delta.inMinutes}m';
  if (delta.inHours < 24) return '${delta.inHours}h';
  if (delta.inDays < 7) return '${delta.inDays}d';
  final weeks = delta.inDays ~/ 7;
  if (weeks < 5) return '${weeks}w';
  final months = delta.inDays ~/ 30;
  if (months < 12) return '${months}mo';
  return '${delta.inDays ~/ 365}y';
}

/// Brand-aware reaction colour used by the heart burst / count emphasis.
Color reactionAccent(BuildContext context) {
  final brightness = Theme.of(context).brightness;
  return brightness == Brightness.dark
      ? const Color(0xFFFF4D6D) // rose for Love feedback
      : const Color(0xFFE8004C);
}
