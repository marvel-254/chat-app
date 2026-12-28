import 'package:flutter/material.dart';

import '../theme/app_colors.dart' as app_colors;

/// Login-only quiet base. Other auth flows keep their existing backdrop.
class BroLoginBackdrop extends StatelessWidget {
  const BroLoginBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: dark ? app_colors.P.bg : Theme.of(context).colorScheme.surface,
        ),
        Positioned.fill(
          child: ExcludeSemantics(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: [
                    const Color(
                      0xFFFFE8BD,
                    ).withValues(alpha: dark ? 0.07 : 0.12),
                    Colors.transparent,
                  ],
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
