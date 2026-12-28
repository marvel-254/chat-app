import 'package:flutter/material.dart';

import 'app_text.dart';

/// The shared BRO visual rhythm for the chats, conversation, and auth flows.
///
/// Layout values deliberately use the 8-point grid. Keeping these values in one
/// place makes the denser Android layouts and the roomier desktop layouts feel
/// related without making either one feel like a scaled-up phone screen.
abstract final class BroSpacing {
  static const double unit = 8;
  static const double xs = 8;
  static const double sm = 16;
  static const double md = 24;
  static const double lg = 32;
  static const double xl = 48;
  static const double xxl = 64;

  static const EdgeInsets screen = EdgeInsets.all(sm);
  static const EdgeInsets screenWide = EdgeInsets.all(lg);
  static const EdgeInsets section = EdgeInsets.symmetric(
    horizontal: md,
    vertical: sm,
  );
}

/// A compact, explicit type scale shared by the redesigned surfaces.
///
/// Space Grotesk is already bundled with the app. Display copy is used for a
/// small number of moments; conversation content keeps a calm 16/14 body scale.
abstract final class BroType {
  static TextStyle display(ThemeData theme, {bool compact = false}) => _base(
    theme,
    TextStyle(
      fontSize: compact ? 32 : 40,
      fontWeight: FontWeight.w700,
      height: 1.04,
      letterSpacing: compact ? -0.9 : -1.4,
    ),
  );

  static TextStyle title(ThemeData theme) => _base(
    theme,
    TextStyle(
      fontSize: 24,
      fontWeight: FontWeight.w700,
      height: 1.15,
      letterSpacing: -0.5,
    ),
  );

  static TextStyle sectionTitle(ThemeData theme) => _base(
    theme,
    TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.w600,
      height: 1.2,
      letterSpacing: -0.25,
    ),
  );

  static TextStyle body(ThemeData theme) => _base(
    theme,
    TextStyle(
      fontSize: 16,
      height: 1.5,
      color: theme.colorScheme.onSurfaceVariant,
    ),
  );

  static TextStyle bodySmall(ThemeData theme) => _base(
    theme,
    TextStyle(
      fontSize: 14,
      height: 1.45,
      color: theme.colorScheme.onSurfaceVariant,
    ),
  );

  static TextStyle label(ThemeData theme) => _base(
    theme,
    TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      height: 1.3,
      letterSpacing: 0.8,
      color: theme.colorScheme.onSurfaceVariant,
    ),
  );

  static TextStyle caption(ThemeData theme) => _base(
    theme,
    TextStyle(
      fontSize: 12,
      height: 1.4,
      color: theme.colorScheme.onSurfaceVariant,
    ),
  );

  static TextStyle button(ThemeData theme) => _base(
    theme,
    TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w700,
      height: 1.2,
      letterSpacing: 0.1,
    ),
  );

  static TextStyle _base(ThemeData theme, TextStyle style) => style.copyWith(
    fontFamily: AppText.fontFamily,
    color: style.color ?? theme.colorScheme.onSurface,
  );
}
