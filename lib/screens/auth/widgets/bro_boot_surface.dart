import 'package:flutter/material.dart';

import '../../../theme/app_colors.dart' as app_colors;
import '../../../theme/app_text.dart';
import '../../../ui/motion.dart';
import 'bro_wordmark.dart';

/// The in-app boot surface: shown while the auth gate waits on the first
/// auth state after Flutter's first frame.
///
/// This is intentionally not a second "splash screen". It is a minimal,
/// brand-continuous view that picks the web entry experience up at the same
/// dark background and wordmark, so the handoff from the HTML splash to the
/// Flutter surface reads as one continuous entry rather than two unmatching
/// loaders. It shows a wordmark + a restrained hairline progress pulse and
/// never leaks user-visible technical copy.
class BroBootSurface extends StatefulWidget {
  const BroBootSurface({super.key});

  @override
  State<BroBootSurface> createState() => _BroBootSurfaceState();
}

class _BroBootSurfaceState extends State<BroBootSurface>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  late final Animation<double> _fade;
  bool? _reduceMotion;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: MotionTokens.pulseLoop),
    )..repeat();
    _fade = CurvedAnimation(parent: _pulse, curve: Curves.easeInOutSine);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = reduceMotionOf(context);
    if (_reduceMotion == reduce) return;
    _reduceMotion = reduce;
    if (reduce) {
      _pulse.stop();
      _pulse.value = 0.5;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BroWordmark(fontSize: 22),
            const SizedBox(height: 28),
            // Restrained hairline progress, not a spinner.
            SizedBox(
              width: 132,
              height: 2,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: scheme.onSurface.withValues(alpha: 0.08),
                ),
                child: FadeTransition(
                  opacity: _fade,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: 0.38,
                      heightFactor: 1,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          gradient: const LinearGradient(
                            colors: [
                              app_colors.P.primary,
                              app_colors.P.primary,
                            ],
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'Getting everything ready',
              style: AppText.subtitle,
            ),
          ],
        ),
      ),
    );
  }
}
