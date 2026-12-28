import 'package:flutter/material.dart';

import '../../../theme/app_colors.dart' as app_colors;
import 'auth_prop.dart';

/// Full-bleed photographic backdrop for the login and sign-up screens.
///
/// On wide screens the portrait occupies the right side and yields to a quiet
/// form column on the left. On phones it becomes a soft upper-band image. The
/// scrim is part of the image treatment, not another decorative glow.
class AuthPropBackdrop extends StatelessWidget {
  const AuthPropBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= app_colors.desktopBreakpoint;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (wide)
                Positioned(
                  top: 0,
                  right: 0,
                  bottom: 0,
                  width: MediaQuery.sizeOf(context).width * 0.58,
                  child: Image.asset(
                    AuthArt.heroPortrait,
                    fit: BoxFit.cover,
                    alignment: Alignment.center,
                    filterQuality: FilterQuality.medium,
                    gaplessPlayback: true,
                  ),
                )
              else
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 320,
                  child: Image.asset(
                    AuthArt.heroPortrait,
                    fit: BoxFit.cover,
                    alignment: Alignment.center,
                    filterQuality: FilterQuality.medium,
                    gaplessPlayback: true,
                  ),
                ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: wide
                        ? const LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            colors: [
                              app_colors.P.bg,
                              Color(0xF2121318),
                              Color(0xB8121318),
                              Color(0x36121318),
                              Colors.transparent,
                            ],
                            stops: [0, 0.38, 0.58, 0.78, 1],
                          )
                        : const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0x9C121318),
                              Color(0xD9121318),
                              app_colors.P.bg,
                            ],
                            stops: [0, 0.48, 0.82],
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
