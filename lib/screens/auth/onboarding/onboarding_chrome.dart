import 'package:flutter/material.dart';

import '../../../theme/app_colors.dart' as app_colors;
import '../../../theme/app_text.dart';
import '../../../ui/motion.dart';
import '../widgets/bro_wordmark.dart';

/// Motion tokens for the onboarding flow. All durations collapse to zero when
/// the OS asks for reduced motion.
abstract final class OnboardingMotion {
  static const reveal = Duration(milliseconds: 650);
  static const page = Duration(milliseconds: 380);
  static const select = Duration(milliseconds: 170);
  static const curve = Curves.easeOutCubic;
}

/// Calm, flat backdrop shared by every onboarding surface: a theme-aware base,
/// one soft volt wash from the top, a muted corner bloom, film grain and a
/// gentle vignette. No 3D, no parallax, no looping animation.
class OnboardingCanvas extends StatelessWidget {
  const OnboardingCanvas({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final primary = theme.colorScheme.primary;

    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: dark ? app_colors.P.bg : app_colors.P.lightBg),
        Positioned(
          top: -220,
          left: 0,
          right: 0,
          height: 460,
          child: ExcludeSemantics(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -0.4),
                  radius: 0.85,
                  colors: [
                    primary.withValues(alpha: dark ? 0.14 : 0.22),
                    primary.withValues(alpha: dark ? 0.04 : 0.07),
                    Colors.transparent,
                  ],
                  stops: const [0, 0.5, 1],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          bottom: -220,
          right: -160,
          width: 420,
          height: 420,
          child: ExcludeSemantics(
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: dark
                      ? [
                          const Color(0xFF3A4024).withValues(alpha: 0.5),
                          const Color(0xFF23241B).withValues(alpha: 0.3),
                          Colors.transparent,
                        ]
                      : [
                          const Color(0xFFDCE6C2).withValues(alpha: 0.5),
                          const Color(0xFFE9E6F2).withValues(alpha: 0.3),
                          Colors.transparent,
                        ],
                  stops: const [0, 0.6, 1],
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: ExcludeSemantics(
            child: Image.asset(
              'assets/images/noise_tile.png',
              repeat: ImageRepeat.repeat,
              filterQuality: FilterQuality.none,
              gaplessPlayback: true,
              opacity: AlwaysStoppedAnimation(dark ? 0.45 : 0.14),
            ),
          ),
        ),
        Positioned.fill(
          child: ExcludeSemantics(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -0.2),
                  radius: 1.2,
                  colors: [
                    Colors.transparent,
                    Colors.black.withValues(alpha: dark ? 0.12 : 0.02),
                    Colors.black.withValues(alpha: dark ? 0.38 : 0.06),
                  ],
                  stops: const [0.55, 0.82, 1],
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// Shared top bar: back action on the left, brand mark next to it, and a quiet
/// Skip action on the right while the user is still inside the tour.
class OnboardingTopBar extends StatelessWidget {
  const OnboardingTopBar({
    super.key,
    required this.canGoBack,
    required this.onBack,
    required this.showSkip,
    required this.onSkip,
    this.busy = false,
  });

  final bool canGoBack;
  final VoidCallback onBack;
  final bool showSkip;
  final VoidCallback onSkip;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: SizedBox(
            height: 44,
            child: Row(
              children: [
                if (canGoBack)
                  IconButton(
                    tooltip: 'Back',
                    onPressed: busy ? null : onBack,
                    iconSize: 20,
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      color: theme.colorScheme.onSurface,
                    ),
                  )
                else
                  const SizedBox(width: 44),
                const SizedBox(width: 2),
                const BroWordmark(fontSize: 15),
                const Spacer(),
                if (showSkip)
                  TextButton(
                    onPressed: busy ? null : onSkip,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      foregroundColor: theme.colorScheme.onSurfaceVariant,
                    ),
                    child: Text(
                      'Skip',
                      style: AppText.button(theme).copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  const SizedBox(width: 44),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Four slim progress segments with 44 px tall tap targets and labelled
/// semantics, replacing the old dots.
class OnboardingProgress extends StatelessWidget {
  const OnboardingProgress({
    super.key,
    required this.currentPage,
    required this.pageCount,
    required this.onPageTap,
  });

  final int currentPage;
  final int pageCount;
  final void Function(int page) onPageTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = reduceMotionOf(context)
        ? Duration.zero
        : OnboardingMotion.select;

    return Semantics(
      container: true,
      label: 'Page ${currentPage + 1} of $pageCount',
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 240),
        child: Row(
          children: [
            for (var i = 0; i < pageCount; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: currentPage == i,
                  label: 'Go to page ${i + 1} of $pageCount',
                  excludeSemantics: true,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => onPageTap(i),
                      borderRadius: BorderRadius.circular(8),
                      mouseCursor: SystemMouseCursors.click,
                      child: SizedBox(
                        height: 40,
                        child: Center(
                          child: AnimatedContainer(
                            duration: duration,
                            curve: Curves.easeOutCubic,
                            height: 4,
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            decoration: BoxDecoration(
                              color: currentPage == i
                                  ? scheme.primary
                                  : scheme.onSurface
                                      .withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Pill CTA used across onboarding. Real Material button for focus, hover,
/// keyboard activation and loading feedback.
class OnboardingPrimaryButton extends StatelessWidget {
  const OnboardingPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.primary = true,
    this.icon,
    this.buttonKey,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final bool primary;
  final IconData? icon;
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fg = primary ? scheme.onPrimary : scheme.onSurface;
    final textStyle = AppText.button(theme).copyWith(
      color: fg,
      letterSpacing: 0.15,
    );

    final child = loading
        ? SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              color: primary ? scheme.onPrimary : scheme.primary,
            ),
          )
        : Row(
            mainAxisSize: MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textStyle,
                ),
              ),
              if (icon != null) ...[
                const SizedBox(width: 8),
                Icon(icon, size: 20, color: fg),
              ],
            ],
          );

    final button = primary
        ? FilledButton(
            key: buttonKey,
            onPressed: loading ? null : onPressed,
            style: FilledButton.styleFrom(
              backgroundColor: scheme.primary,
              foregroundColor: scheme.onPrimary,
              disabledBackgroundColor: scheme.primary.withValues(alpha: 0.55),
              disabledForegroundColor: scheme.onPrimary,
              elevation: 0,
              shape: const StadiumBorder(),
              textStyle: textStyle,
              padding: const EdgeInsets.symmetric(horizontal: 24),
            ),
            child: child,
          )
        : OutlinedButton(
            key: buttonKey,
            onPressed: loading ? null : onPressed,
            style: OutlinedButton.styleFrom(
              foregroundColor: scheme.onSurface,
              backgroundColor: scheme.surface.withValues(
                alpha: theme.brightness == Brightness.dark ? 0.35 : 0.7,
              ),
              side: BorderSide(
                color: scheme.outline.withValues(alpha: 0.5),
              ),
              shape: const StadiumBorder(),
              textStyle: textStyle,
              padding: const EdgeInsets.symmetric(horizontal: 24),
            ),
            child: child,
          );

    return Container(
      width: double.infinity,
      height: 56,
      decoration: primary
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              boxShadow: [
                BoxShadow(
                  color: scheme.primary
                      .withValues(alpha: loading || onPressed == null ? 0.0 : 0.24),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            )
          : null,
      child: button,
    );
  }
}

/// Selectable survey tile with clear selected state, focus ring and semantics.
class SurveyOptionTile extends StatefulWidget {
  const SurveyOptionTile({
    super.key,
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<SurveyOptionTile> createState() => _SurveyOptionTileState();
}

class _SurveyOptionTileState extends State<SurveyOptionTile> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final duration =
        reduceMotionOf(context) ? Duration.zero : OnboardingMotion.select;
    final selected = widget.selected;

    return Semantics(
      button: true,
      selected: selected,
      label: '${widget.label}. ${widget.subtitle}',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: widget.onTap,
          onFocusChange: (value) => setState(() => _focused = value),
          mouseCursor: SystemMouseCursors.click,
          child: AnimatedContainer(
            duration: duration,
            curve: Curves.easeOut,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: selected
                  ? scheme.primary.withValues(alpha: dark ? 0.16 : 0.16)
                  : (dark
                          ? scheme.surfaceContainerHigh
                          : scheme.surfaceContainerLowest)
                      .withValues(alpha: dark ? 0.55 : 0.82),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: _focused
                    ? scheme.primary
                    : selected
                        ? scheme.primary
                        : scheme.outline.withValues(alpha: 0.35),
                width: _focused || selected ? 1.5 : 1,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedContainer(
                  duration: duration,
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: selected
                        ? scheme.primary
                        : scheme.surface.withValues(alpha: dark ? 0.7 : 1),
                    borderRadius: BorderRadius.circular(11),
                    border: selected
                        ? null
                        : Border.all(
                            color: scheme.outline.withValues(alpha: 0.4),
                          ),
                  ),
                  child: Icon(
                    widget.icon,
                    size: 18,
                    color: selected ? scheme.onPrimary : scheme.onSurface,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.label,
                        style: AppText.body(theme).copyWith(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        widget.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption(theme).copyWith(
                          fontSize: 12,
                          height: 1.3,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: AnimatedOpacity(
                    duration: duration,
                    opacity: selected ? 1 : 0.35,
                    child: Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.circle_outlined,
                      size: 18,
                      color: selected
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Friendly inline error for persistence failures.
class OnboardingErrorCard extends StatelessWidget {
  const OnboardingErrorCard({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.error.withValues(alpha: 0.10),
        border: Border.all(color: scheme.error.withValues(alpha: 0.32)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 19, color: scheme.error),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: scheme.error,
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
