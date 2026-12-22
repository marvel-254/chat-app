import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_colors.dart' as app_colors;
import '../../theme/app_text.dart';
import 'motion.dart';

/// ============================================================================
/// PREMIUM ONBOARDING MOTION SYSTEM
/// ============================================================================
/// Cinematic motion primitives for the BRO premium onboarding experience.
/// All animations respect reduce motion settings via reduceMotionOf(context).
///
/// Motion Philosophy:
/// - Cinematic hero reveals (slow, deliberate)
/// - Staggered text entrances (professional polish)
/// - Product demo animations (demonstrate real capabilities)
/// - Spring-based micro-interactions (tactile feedback)
/// - Refined page transitions (smooth, professional)
/// ============================================================================

/// Timing constants for premium onboarding animations.
abstract final class OnboardingMotionTokens {
  // Entrance durations — slower for cinematic feel
  static const heroReveal = Duration(milliseconds: 900);
  static const textStagger = Duration(milliseconds: 120);
  static const propReveal = Duration(milliseconds: 700);
  static const demoStagger = Duration(milliseconds: 200);
  static const reactionSpring = Duration(milliseconds: 400);
  static const pageTransition = Duration(milliseconds: 500);
  static const buttonFeedback = Duration(milliseconds: 100);
  static const selectionPop = Duration(milliseconds: 280);
  static const waveformCycle = Duration(milliseconds: 1600);
  static const messageAppear = Duration(milliseconds: 350);

  // Easing
  static const cinematicEasing = Curves.easeOutCubic;
  static const textEasing = Curves.easeOutQuart;
  static const springEasing = Curves.elasticOut;
  static const reactionEasing = Curves.easeOutBack;
  static const smoothEasing = Curves.easeInOutCubic;

  // Spring physics for micro-interactions
  static const springMass = 1.0;
  static const springStiffness = 280.0;
  static const springDamping = 16.0;
}

/// Wordmark entrance animation with scale + fade + glow effect.
class CinematicWordmark extends StatefulWidget {
  const CinematicWordmark({
    super.key,
    this.animate = true,
  });

  final bool animate;

  @override
  State<CinematicWordmark> createState() => _CinematicWordmarkState();
}

class _CinematicWordmarkState extends State<CinematicWordmark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: OnboardingMotionTokens.heroReveal,
    );

    _scale = Tween<double>(begin: 0.7, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.7, curve: Curves.easeOutBack),
      ),
    );

    _fade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.1, 0.5, curve: Curves.easeOut),
      ),
    );

    if (widget.animate) {
      _controller.forward();
    } else {
      _controller.value = 1.0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Read reduce-motion after mount (MediaQuery is inherited; not in initState).
    if (widget.animate && reduceMotionOf(context)) {
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = widget.animate && !reduceMotionOf(context);
    if (!reduce) {
      return const _WordmarkStatic();
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Transform.scale(
          scale: _scale.value,
          child: Opacity(
            opacity: _fade.value,
            child: _WordmarkStatic(),
          ),
        );
      },
    );
  }
}

class _WordmarkStatic extends StatelessWidget {
  const _WordmarkStatic();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                app_colors.P.primary,
                const Color(0xFFC7EF00),
              ],
            ),
            borderRadius: BorderRadius.circular(10),
            boxShadow: [
              BoxShadow(
                color: app_colors.P.primary.withValues(alpha: 0.35),
                blurRadius: 12,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: const Center(
            child: Text(
              'B',
              style: TextStyle(
                color: Colors.black,
                fontSize: 22,
                fontWeight: FontWeight.w900,
                height: 1,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          'BRO',
          style: AppText.wordmark(Theme.of(context)),
        ),
      ],
    );
  }
}

/// Staggered text entrance for premium headlines.
class StaggeredText extends StatefulWidget {
  const StaggeredText({
    super.key,
    required this.text,
    required this.style,
    this.staggerIndex = 0,
    this.animate = true,
  });

  final String text;
  final TextStyle style;
  final int staggerIndex;
  final bool animate;

  @override
  State<StaggeredText> createState() => _StaggeredTextState();
}

class _StaggeredTextState extends State<StaggeredText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );

    _fade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOut),
    );

    _slide = Tween<Offset>(
      begin: const Offset(0, 0.15),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutQuart),
    );

    if (!widget.animate) {
      _controller.value = 1.0;
    } else {
      final delay = OnboardingMotionTokens.textStagger * widget.staggerIndex;
      Future.delayed(delay, () {
        if (mounted && !_reduced) _controller.forward();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Read reduce-motion after mount (MediaQuery is inherited; not in initState).
    if (widget.animate && reduceMotionOf(context)) {
      _reduced = true;
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animate || reduceMotionOf(context)) {
      return Text(widget.text, style: widget.style);
    }

    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(
        position: _slide,
        child: Text(widget.text, style: widget.style),
      ),
    );
  }
}

/// Premium primary button with spring feedback.
class PremiumButton extends StatefulWidget {
  const PremiumButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.loading = false,
    this.primary = true,
    this.fullWidth = true,
    this.height = 56,
  });

  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;
  final bool loading;
  final bool primary;
  final bool fullWidth;
  final double height;

  @override
  State<PremiumButton> createState() => _PremiumButtonState();
}

class _PremiumButtonState extends State<PremiumButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: OnboardingMotionTokens.buttonFeedback,
      lowerBound: -0.08,
      upperBound: 1.08,
    );
    _scale = Tween<double>(begin: 1.0, end: 0.96).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onTapDown(TapDownDetails _) {
    if (widget.onPressed != null && !widget.loading) {
      _controller.animateTo(1.0, duration: const Duration(milliseconds: 80));
    }
  }

  void _onTapUp(TapUpDetails _) {
    if (widget.onPressed != null && !widget.loading) {
      _controller.animateTo(0.0, duration: const Duration(milliseconds: 120));
    }
  }

  void _onTapCancel() {
    if (widget.onPressed != null && !widget.loading) {
      _controller.animateTo(0.0, duration: const Duration(milliseconds: 120));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduce = reduceMotionOf(context);

    return GestureDetector(
      onTapDown: reduce ? null : _onTapDown,
      onTapUp: reduce ? null : _onTapUp,
      onTapCancel: reduce ? null : _onTapCancel,
      onTap: widget.loading ? null : widget.onPressed,
      child: AnimatedBuilder(
        animation: _scale,
        builder: (context, child) {
          return Transform.scale(
            scale: reduce ? 1.0 : _scale.value,
            child: child,
          );
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: widget.fullWidth ? double.infinity : null,
          height: widget.height,
          decoration: BoxDecoration(
            color: widget.primary
                ? (widget.onPressed != null && !widget.loading
                    ? theme.colorScheme.primary
                    : theme.colorScheme.primary.withValues(alpha: 0.6))
                : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            border: widget.primary
                ? null
                : Border.all(
                    color: theme.colorScheme.primary,
                    width: 1.5,
                  ),
            boxShadow: widget.primary && widget.onPressed != null
                ? [
                    BoxShadow(
                      color: theme.colorScheme.primary.withValues(alpha: 0.3),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Center(
            child: widget.loading
                ? SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: app_colors.P.darkOnAccent,
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        widget.label,
                        style: AppText.button(theme).copyWith(
                          color: widget.primary
                              ? app_colors.P.darkOnAccent
                              : theme.colorScheme.primary,
                        ),
                      ),
                      if (widget.icon != null) ...[
                        const SizedBox(width: 8),
                        Icon(
                          widget.icon,
                          size: 20,
                          color: widget.primary
                              ? app_colors.P.darkOnAccent
                              : theme.colorScheme.primary,
                        ),
                      ],
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Animated message bubble for the conversations demo.
class AnimatedMessageBubble extends StatefulWidget {
  const AnimatedMessageBubble({
    super.key,
    required this.text,
    required this.isSent,
    required this.showAvatar,
    this.avatarColor,
    this.showReadReceipt = false,
    this.animate = true,
    this.delay = Duration.zero,
  });

  final String text;
  final bool isSent;
  final bool showAvatar;
  final Color? avatarColor;
  final bool showReadReceipt;
  final bool animate;
  final Duration delay;

  @override
  State<AnimatedMessageBubble> createState() => _AnimatedMessageBubbleState();
}

class _AnimatedMessageBubbleState extends State<AnimatedMessageBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: OnboardingMotionTokens.messageAppear,
    );

    _fade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOut),
    );

    _slide = Tween<Offset>(
      begin: const Offset(0, 0.2),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutQuart),
    );

    if (!widget.animate) {
      _controller.value = 1.0;
    } else {
      Future.delayed(widget.delay, () {
        if (mounted && !_reduced) _controller.forward();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Read reduce-motion after mount (MediaQuery is inherited; not in initState).
    if (widget.animate && reduceMotionOf(context)) {
      _reduced = true;
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduce = !widget.animate || reduceMotionOf(context);

    final bubble = Row(
      mainAxisAlignment:
          widget.isSent ? MainAxisAlignment.end : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (!widget.isSent && widget.showAvatar) ...[
          CircleAvatar(
            radius: 14,
            backgroundColor:
                (widget.avatarColor ?? theme.colorScheme.primary)
                    .withValues(alpha: 0.2),
            child: Text(
              'A',
              style: TextStyle(
                color: widget.avatarColor ?? theme.colorScheme.primary,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.55,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: widget.isSent
                ? theme.colorScheme.primary
                : theme.colorScheme.surface,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(18),
              topRight: const Radius.circular(18),
              bottomLeft:
                  widget.isSent ? const Radius.circular(18) : Radius.zero,
              bottomRight:
                  widget.isSent ? Radius.zero : const Radius.circular(18),
            ),
            border: widget.isSent
                ? null
                : Border.all(
                    color: theme.colorScheme.outline.withValues(alpha: 0.2),
                  ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                widget.text,
                style: TextStyle(
                  color: widget.isSent
                      ? app_colors.P.darkOnAccent
                      : theme.colorScheme.onSurface,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
              if (widget.showReadReceipt) ...[
                const SizedBox(height: 3),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.done_all_rounded,
                      size: 14,
                      color: widget.isSent
                          ? app_colors.P.darkOnAccent.withValues(alpha: 0.7)
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      'Read',
                      style: TextStyle(
                        fontSize: 10,
                        color: widget.isSent
                            ? app_colors.P.darkOnAccent.withValues(alpha: 0.7)
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (widget.isSent && widget.showAvatar) ...[
          const SizedBox(width: 8),
          CircleAvatar(
            radius: 14,
            backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.2),
            child: Text(
              'Y',
              style: TextStyle(
                color: theme.colorScheme.primary,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ],
    );

    if (reduce) return bubble;

    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(
        position: _slide,
        child: bubble,
      ),
    );
  }
}

/// Animated voice note waveform.
class AnimatedVoiceNote extends StatefulWidget {
  const AnimatedVoiceNote({
    super.key,
    this.animate = true,
    this.duration = const Duration(seconds: 3),
  });

  final bool animate;
  final Duration duration;

  @override
  State<AnimatedVoiceNote> createState() => _AnimatedVoiceNoteState();
}

class _AnimatedVoiceNoteState extends State<AnimatedVoiceNote>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  final _random = math.Random();

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: OnboardingMotionTokens.waveformCycle,
    );

    if (widget.animate) {
      _controller.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Read reduce-motion after mount (MediaQuery is inherited; not in initState).
    if (widget.animate && reduceMotionOf(context)) {
      _controller.stop();
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduce = !widget.animate || reduceMotionOf(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: theme.colorScheme.outline.withValues(alpha: 0.2),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.mic_rounded,
            size: 18,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 80,
            height: 24,
            child: CustomPaint(
              painter: _WaveformPainter(
                progress: reduce ? 1.0 : _controller.value,
                color: theme.colorScheme.primary,
                random: _random,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '0:03',
            style: TextStyle(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.progress,
    required this.color,
    required this.random,
  });

  final double progress;
  final Color color;
  final math.Random random;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

    final barCount = 20;
    final barWidth = size.width / (barCount * 2 - 1);
    final maxHeight = size.height * 0.9;

    for (var i = 0; i < barCount; i++) {
      final phase = (i / barCount + progress) % 1.0;
      // Creates a wave pattern that moves left-to-right
      final waveValue = math.sin(phase * math.pi * 2);
      // Add some randomness for organic look
      final randomFactor = 0.3 + (i % 3) * 0.2;
      final barHeight = maxHeight * (0.3 + 0.7 * (waveValue * 0.5 + 0.5)) * randomFactor;
      
      final x = i * barWidth * 2 + barWidth / 2;
      final y1 = (size.height - barHeight) / 2;
      final y2 = (size.height + barHeight) / 2;

      canvas.drawLine(Offset(x, y1), Offset(x, y2), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// Animated reaction badge.
class AnimatedReaction extends StatefulWidget {
  const AnimatedReaction({
    super.key,
    required this.emoji,
    this.animate = true,
    this.delay = Duration.zero,
  });

  final String emoji;
  final bool animate;
  final Duration delay;

  @override
  State<AnimatedReaction> createState() => _AnimatedReactionState();
}

class _AnimatedReactionState extends State<AnimatedReaction>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: OnboardingMotionTokens.reactionSpring,
    );

    _scale = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutBack,
      ),
    );

    if (!widget.animate) {
      _controller.value = 1.0;
    } else {
      Future.delayed(widget.delay, () {
        if (mounted && !_reduced) _controller.forward();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Read reduce-motion after mount (MediaQuery is inherited; not in initState).
    if (widget.animate && reduceMotionOf(context)) {
      _reduced = true;
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animate || reduceMotionOf(context)) {
      return _buildReaction();
    }

    return ScaleTransition(
      scale: _scale,
      child: _buildReaction(),
    );
  }

  Widget _buildReaction() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.3),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Text(
        widget.emoji,
        style: const TextStyle(fontSize: 16),
      ),
    );
  }
}

/// Premium feature card with animated entrance.
class PremiumFeatureCard extends StatefulWidget {
  const PremiumFeatureCard({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.animated = true,
    this.index = 0,
  });

  final IconData icon;
  final String title;
  final String description;
  final bool animated;
  final int index;

  @override
  State<PremiumFeatureCard> createState() => _PremiumFeatureCardState();
}

class _PremiumFeatureCardState extends State<PremiumFeatureCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );

    _fade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOut),
    );

    _slide = Tween<Offset>(
      begin: const Offset(0, 0.2),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutQuart),
    );

    if (!widget.animated) {
      _controller.value = 1.0;
    } else {
      Future.delayed(
        OnboardingMotionTokens.demoStagger * widget.index,
        () {
          if (mounted && !_reduced) _controller.forward();
        },
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Read reduce-motion after mount (MediaQuery is inherited; not in initState).
    if (widget.animated && reduceMotionOf(context)) {
      _reduced = true;
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduce = !widget.animated || reduceMotionOf(context);

    final card = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.outline.withValues(alpha: 0.15),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              widget.icon,
              size: 20,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.title,
                  style: TextStyle(
                    color: theme.colorScheme.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.description,
                  style: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (reduce) return card;

    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(
        position: _slide,
        child: card,
      ),
    );
  }
}

/// Premium selection chip for personalization survey.
class PremiumSelectionChip extends StatefulWidget {
  const PremiumSelectionChip({
    super.key,
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.animate = true,
  });

  final String label;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final bool animate;

  @override
  State<PremiumSelectionChip> createState() => _PremiumSelectionChipState();
}

class _PremiumSelectionChipState extends State<PremiumSelectionChip>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: OnboardingMotionTokens.selectionPop,
    );
    _scale = Tween<double>(begin: 1.0, end: 0.94).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduce = !widget.animate || reduceMotionOf(context);

    return GestureDetector(
      onTapDown: reduce ? null : (_) => _controller.forward(),
      onTapUp: reduce ? null : (_) => _controller.reverse(),
      onTapCancel: reduce ? null : () => _controller.reverse(),
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: _scale,
        builder: (context, child) {
          return Transform.scale(
            scale: reduce ? 1.0 : _scale.value,
            child: child,
          );
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: widget.selected
                ? theme.colorScheme.primary.withValues(alpha: 0.14)
                : theme.colorScheme.surface.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: widget.selected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurface.withValues(alpha: 0.16),
              width: widget.selected ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: widget.selected
                      ? theme.colorScheme.primary
                      : theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  widget.icon,
                  size: 20,
                  color: widget.selected
                      ? app_colors.P.darkOnAccent
                      : theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.label,
                      style: AppText.body(theme).copyWith(
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    Text(
                      widget.subtitle,
                      style: AppText.caption(theme).copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                child: Icon(
                  widget.selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: widget.selected
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                  size: 22,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Page indicator with refined styling.
class PremiumPageIndicator extends StatelessWidget {
  const PremiumPageIndicator({
    super.key,
    required this.currentPage,
    required this.pageCount,
    required this.onPageTap,
  });

  final int currentPage;
  final int pageCount;
  final void Function(int) onPageTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: 'Page ${currentPage + 1} of $pageCount',
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(pageCount, (i) {
          final isActive = currentPage == i;
          return Semantics(
            button: true,
            selected: isActive,
            label: 'Go to page ${i + 1} of $pageCount',
            child: GestureDetector(
              onTap: () => onPageTap(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: isActive ? 28 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: isActive
                        ? theme.colorScheme.primary
                        : theme.colorScheme.primary.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// Atmospheric glow layer for premium pages.
class AtmosphericGlow extends StatelessWidget {
  const AtmosphericGlow({
    super.key,
    this.topRight = true,
    this.bottomLeft = true,
    this.intensity = 0.17,
  });

  final bool topRight;
  final bool bottomLeft;
  final double intensity;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (topRight)
          Positioned(
            top: -160,
            right: -140,
            width: 320,
            height: 320,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    app_colors.P.primary.withValues(alpha: intensity),
                    app_colors.P.primary.withValues(alpha: intensity * 0.3),
                    Colors.transparent,
                  ],
                  stops: const [0, 0.5, 1],
                ),
              ),
            ),
          ),
        if (bottomLeft)
          Positioned(
            bottom: -180,
            left: -160,
            width: 360,
            height: 360,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    const Color(0xFF3A4024).withValues(alpha: 0.5),
                    const Color(0xFF23241B).withValues(alpha: 0.3),
                    Colors.transparent,
                  ],
                  stops: const [0, 0.55, 1],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Cinematic scene container for onboarding pages.
class CinematicScene extends StatelessWidget {
  const CinematicScene({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // Base background
        const ColoredBox(color: app_colors.P.bg),
        // Film grain
        Positioned.fill(
          child: Image.asset(
            'assets/images/noise_tile.png',
            repeat: ImageRepeat.repeat,
            filterQuality: FilterQuality.none,
            gaplessPlayback: true,
            opacity: const AlwaysStoppedAnimation(0.5),
          ),
        ),
        // Vignette
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.1, -0.3),
                radius: 1.3,
                colors: [
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.12),
                  Colors.black.withValues(alpha: 0.4),
                ],
                stops: const [0.5, 0.78, 1.0],
              ),
            ),
          ),
        ),
        // Content
        child,
      ],
    );
  }
}
