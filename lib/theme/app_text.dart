import 'package:flutter/material.dart';

import 'app_colors.dart' as app_colors;

/// Type scale for BRO's auth surfaces, set in Space Grotesk.
///
/// Centralizing these keeps the login and onboarding screens on one rhythm
/// instead of hand-tuned sizes at every callsite. Body copy stays on the
/// platform default font family via the ambient ThemeData.
abstract final class AppText {
  static const fontFamily = 'Space Grotesk';

  /// Theme-aware text style: keeps the Space Grotesk family and size rhythm
  /// while taking color (and, where the theme supplies one, weight/height)
  /// from the active ThemeData so light mode, high contrast and the user's
  /// accent all apply.
  static TextStyle _base(ThemeData theme, TextStyle style) => style.copyWith(
        color: style.color ?? theme.colorScheme.onSurface,
        fontFamily: fontFamily,
      );


  /// Heavy BRO letterforms (wordmark, splash).
  static TextStyle wordmark(ThemeData theme) => _base(theme, TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 15,
    height: 1.0,
    letterSpacing: 3.2,
    color: theme.colorScheme.onSurface,
  ));

  /// Largest display style — onboarding hero titles.
  static TextStyle displayXL(ThemeData theme) => _base(theme, TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 42,
    height: 1.0,
    letterSpacing: -1.8,
    color: theme.colorScheme.onSurface,
  ));

  /// Display for compact/short layouts.
  static TextStyle displayLG(ThemeData theme) => _base(theme, TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 33,
    height: 1.02,
    letterSpacing: -1.1,
    color: theme.colorScheme.onSurface,
  ));

  /// Login hero headline.
  static TextStyle heroTitle(ThemeData theme) => _base(theme, TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 28,
    height: 1.02,
    letterSpacing: -0.8,
    color: theme.colorScheme.onSurface,
  ));

  /// Login compact-header headline (short screens / keyboard open).
  static TextStyle heroTitleCompact(ThemeData theme) => _base(theme, TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 26,
    height: 1.05,
    letterSpacing: -0.6,
    color: theme.colorScheme.onSurface,
  ));

  /// Small uppercase eyebrow chip labels.
  static TextStyle eyebrow(ThemeData theme) => _base(theme, TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 9,
    letterSpacing: 1.05,
    color: theme.colorScheme.onSurfaceVariant,
  ));

  /// Uppercase field labels above inputs.
  static TextStyle fieldLabel(ThemeData theme) => _base(theme, TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 11,
    letterSpacing: 0.08,
    color: theme.colorScheme.onSurfaceVariant,
  ));

  /// Subtitle under display headings.
  static TextStyle subtitle(ThemeData theme) => _base(theme, TextStyle(
    fontFamily: fontFamily,
    fontSize: 12,
    color: theme.colorScheme.onSurfaceVariant,
  ));

  /// Body copy at reading size.
  static TextStyle body(ThemeData theme) => _base(theme, TextStyle(
    fontFamily: fontFamily,
    fontSize: 14,
    height: 1.55,
    color: theme.colorScheme.onSurfaceVariant,
  ));

  /// Heading style for onboarding pages.
  static const heading = TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 36,
    height: 1.15,
    letterSpacing: -1.2,
    color: app_colors.P.text,
  );

  /// Subheading for onboarding pages — slightly smaller than display.
  static const subheading = TextStyle(
    fontFamily: fontFamily,
    fontSize: 16,
    height: 1.5,
    color: app_colors.P.muted,
  );

  /// Micro captions (footer, helper lines).
  static TextStyle caption(ThemeData theme) => _base(theme, TextStyle(
    fontFamily: fontFamily,
    fontSize: 11,
    height: 1.35,
    color: theme.colorScheme.onSurfaceVariant,
  ));

  /// Button label style.
  static TextStyle button(ThemeData theme) => _base(theme, TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 16,
    letterSpacing: 0.3,
    color: theme.colorScheme.onPrimary,
  ));

  /// Small divider label for the OAuth block.
  static TextStyle oauthDivider(ThemeData theme) => _base(theme, TextStyle(
    fontFamily: fontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.2,
    color: theme.colorScheme.onSurfaceVariant,
  ));

  /// OAuth button label.
  static TextStyle oauthButton(ThemeData theme) => _base(theme, TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w600,
    fontSize: 14,
    letterSpacing: 0.1,
  ));
}
