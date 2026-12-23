import 'package:flutter/material.dart';

/// Flat, brand-consistent illustrations composed in code (no image assets, no
/// depth tricks). Each scene fits a 320 × 250 canvas and scales with [FittedBox]
/// so it never overflows at any width or text scale.
enum OnboardingArtKind { talk, circle, signal }

class OnboardingArt extends StatelessWidget {
  const OnboardingArt({super.key, required this.kind});

  final OnboardingArtKind kind;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: 320,
          height: 250,
          child: switch (kind) {
            OnboardingArtKind.talk => const _TalkArt(),
            OnboardingArtKind.circle => const _CircleArt(),
            OnboardingArtKind.signal => const _SignalArt(),
          },
        ),
      ),
    );
  }
}

BoxShadow _softShadow(bool dark, {double blur = 22, double y = 10}) {
  return BoxShadow(
    color: Colors.black.withValues(alpha: dark ? 0.30 : 0.08),
    blurRadius: blur,
    offset: Offset(0, y),
  );
}

class _TalkArt extends StatelessWidget {
  const _TalkArt();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final surface = dark
        ? scheme.surfaceContainerHigh
        : scheme.surfaceContainerLowest;
    final border = scheme.outline.withValues(alpha: dark ? 0.32 : 0.16);
    final primary = scheme.primary;

    return Stack(
      children: [
        Positioned(
          left: 54,
          top: 16,
          child: Container(
            width: 206,
            height: 206,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: primary.withValues(alpha: dark ? 0.12 : 0.14),
            ),
          ),
        ),
        // Incoming bubble.
        Positioned(
          left: 18,
          top: 40,
          child: Container(
            width: 176,
            height: 72,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(24),
                topRight: Radius.circular(24),
                bottomRight: Radius.circular(24),
                bottomLeft: Radius.circular(8),
              ),
              border: Border.all(color: border),
              boxShadow: [_softShadow(dark)],
            ),
            child: Row(
              children: [
                for (var i = 0; i < 3; i++)
                  Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.only(right: 7),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: scheme.onSurfaceVariant
                          .withValues(alpha: 0.55 - i * 0.12),
                    ),
                  ),
              ],
            ),
          ),
        ),
        // Outgoing bubble.
        Positioned(
          right: 12,
          top: 88,
          child: Container(
            width: 162,
            height: 68,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            decoration: BoxDecoration(
              color: primary,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(24),
                topRight: Radius.circular(24),
                bottomRight: Radius.circular(8),
                bottomLeft: Radius.circular(24),
              ),
              boxShadow: [
                BoxShadow(
                  color: primary.withValues(alpha: dark ? 0.28 : 0.24),
                  blurRadius: 22,
                  offset: const Offset(0, 9),
                ),
              ],
            ),
            child: Row(
              children: [
                Icon(Icons.done_all_rounded,
                    size: 18, color: scheme.onPrimary),
                const SizedBox(width: 10),
                _bar(scheme.onPrimary.withValues(alpha: 0.9), 54),
                const SizedBox(width: 6),
                _bar(scheme.onPrimary.withValues(alpha: 0.55), 26),
              ],
            ),
          ),
        ),
        // Voice note pill.
        Positioned(
          left: 36,
          bottom: 34,
          child: Container(
            width: 196,
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: border),
              boxShadow: [_softShadow(dark, blur: 18, y: 7)],
            ),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: primary.withValues(alpha: dark ? 0.18 : 0.16),
                  ),
                  child: Icon(Icons.mic_rounded, size: 18, color: primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Row(
                    children: [
                      for (final h in const [6.0, 14.0, 9.0, 19.0, 11.0, 16.0, 7.0])
                        Container(
                          width: 3,
                          height: h,
                          margin: const EdgeInsets.only(right: 4),
                          decoration: BoxDecoration(
                            color: primary
                                .withValues(alpha: h > 12 ? 0.85 : 0.45),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        // A quiet reaction chip.
        Positioned(
          right: 30,
          bottom: 22,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: surface,
              border: Border.all(color: border),
              boxShadow: [_softShadow(dark, blur: 14, y: 5)],
            ),
            child: Icon(Icons.favorite_rounded, size: 19, color: primary),
          ),
        ),
        Positioned(
          right: 56,
          top: 22,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: scheme.secondaryContainer,
              border: Border.all(color: border),
            ),
            child: Icon(Icons.person_rounded,
                size: 18, color: scheme.onSecondaryContainer),
          ),
        ),
      ],
    );
  }

  Widget _bar(Color color, double width) => Container(
        width: width,
        height: 7,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(4),
        ),
      );
}

class _CircleArt extends StatelessWidget {
  const _CircleArt();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final surface = dark
        ? scheme.surfaceContainerHigh
        : scheme.surfaceContainerLowest;
    final border = scheme.outline.withValues(alpha: dark ? 0.32 : 0.16);
    final primary = scheme.primary;

    Widget avatar({required double left, required double top}) {
      return Positioned(
        left: left,
        top: top,
        child: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: surface,
            border: Border.all(color: border),
            boxShadow: [_softShadow(dark, blur: 14, y: 5)],
          ),
          child: Icon(Icons.person_rounded,
              size: 22, color: scheme.onSurfaceVariant),
        ),
      );
    }

    return Stack(
      children: [
        Positioned(
          left: 54,
          top: 10,
          child: Container(
            width: 212,
            height: 212,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: primary.withValues(alpha: dark ? 0.10 : 0.12),
            ),
          ),
        ),
        Positioned(
          left: 62,
          top: 24,
          child: Container(
            width: 196,
            height: 196,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: scheme.outline.withValues(alpha: dark ? 0.4 : 0.22),
              ),
            ),
          ),
        ),
        Positioned(
          left: 88,
          top: 50,
          child: Container(
            width: 144,
            height: 144,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: primary.withValues(alpha: 0.32)),
            ),
          ),
        ),
        Positioned(
          left: 108,
          top: 73,
          child: Container(
            width: 104,
            height: 104,
            decoration: BoxDecoration(
              color: primary,
              borderRadius: BorderRadius.circular(32),
              boxShadow: [
                BoxShadow(
                  color: primary.withValues(alpha: dark ? 0.30 : 0.26),
                  blurRadius: 26,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Icon(Icons.groups_rounded,
                size: 48, color: scheme.onPrimary),
          ),
        ),
        avatar(left: 136, top: 4),
        avatar(left: 250, top: 102),
        avatar(left: 166, top: 196),
        avatar(left: 24, top: 102),
        Positioned(
          left: 206,
          top: 160,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: surface,
              border: Border.all(color: primary.withValues(alpha: 0.4)),
              boxShadow: [_softShadow(dark, blur: 12, y: 4)],
            ),
            child: Icon(Icons.favorite_rounded, size: 17, color: primary),
          ),
        ),
      ],
    );
  }
}

class _SignalArt extends StatelessWidget {
  const _SignalArt();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final surface = dark
        ? scheme.surfaceContainerHigh
        : scheme.surfaceContainerLowest;
    final border = scheme.outline.withValues(alpha: dark ? 0.32 : 0.16);
    final primary = scheme.primary;

    Widget sideTile({
      required double left,
      required double top,
      required IconData icon,
    }) {
      return Positioned(
        left: left,
        top: top,
        child: Container(
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: border),
            boxShadow: [_softShadow(dark, blur: 16, y: 6)],
          ),
          child: Icon(icon, size: 24, color: primary),
        ),
      );
    }

    return Stack(
      children: [
        Positioned(
          left: 50,
          top: 4,
          child: Container(
            width: 220,
            height: 220,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: scheme.outline.withValues(alpha: dark ? 0.35 : 0.18),
              ),
            ),
          ),
        ),
        Positioned(
          left: 82,
          top: 36,
          child: Container(
            width: 156,
            height: 156,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: primary.withValues(alpha: 0.28)),
            ),
          ),
        ),
        Positioned(
          left: 108,
          top: 66,
          child: Container(
            width: 104,
            height: 104,
            decoration: BoxDecoration(
              color: primary,
              borderRadius: BorderRadius.circular(32),
              boxShadow: [
                BoxShadow(
                  color: primary.withValues(alpha: dark ? 0.30 : 0.26),
                  blurRadius: 26,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child:
                Icon(Icons.bolt_rounded, size: 54, color: scheme.onPrimary),
          ),
        ),
        sideTile(left: 34, top: 42, icon: Icons.mic_rounded),
        sideTile(left: 230, top: 138, icon: Icons.call_rounded),
        Positioned(
          left: 116,
          top: 188,
          child: Container(
            width: 88,
            height: 34,
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(17),
              border: Border.all(color: border),
              boxShadow: [_softShadow(dark, blur: 12, y: 4)],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < 3; i++)
                  Container(
                    width: 7,
                    height: 7,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: primary.withValues(alpha: 0.85 - i * 0.2),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
