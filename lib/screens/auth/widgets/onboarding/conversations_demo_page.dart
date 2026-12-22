import 'package:flutter/material.dart';

import '../../../../theme/app_text.dart';
import '../../../../ui/motion.dart';
import '../../../../ui/onboarding_motion.dart';

/// ============================================================================
/// Experience B — CONVERSATIONS DEMO
/// Animated demonstration of BRO's messaging capabilities:
/// - Real-time message bubbles with typing indicators
/// - Voice notes with waveform animation
/// - Reactions with emoji display
/// - Read receipts showing message status
final class ConversationsDemoPage extends StatefulWidget {
  const ConversationsDemoPage({super.key});

  @override
  State<ConversationsDemoPage> createState() => _ConversationsDemoPageState();
}

class _ConversationsDemoPageState extends State<ConversationsDemoPage>
    with TickerProviderStateMixin {
  late final AnimationController _demoController;
  late final Animation<double> _fadeContent;
  late final Animation<Offset> _slideContent;

  @override
  void initState() {
    super.initState();
    _demoController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );

    _fadeContent = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _demoController,
        curve: const Interval(0.2, 0.7, curve: Curves.easeOut),
      ),
    );

    _slideContent = Tween<Offset>(
      begin: const Offset(0, 0.06),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _demoController,
        curve: const Interval(0.2, 0.7, curve: Curves.easeOutQuart),
      ),
    );

    _demoController.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Read reduce-motion after mount (MediaQuery is inherited; not in initState).
    if (reduceMotionOf(context)) {
      _demoController.value = 1.0;
    }
  }

  @override
  void dispose() {
    _demoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return CinematicScene(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Full-bleed atmospheric glow overlay
          const Positioned.fill(
            child: AtmosphericGlow(
              topRight: true,
              intensity: 0.1,
            ),
          ),
          // Content
          Positioned.fill(
            child: SafeArea(
              child: AnimatedBuilder(
                animation: _demoController,
                builder: (context, _) {
                  return FadeTransition(
                    opacity: _fadeContent,
                    child: SlideTransition(
                      position: _slideContent,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Column(
                          children: [
                            const Spacer(flex: 2),
                            // Header
                            Text(
                              'Real conversations, no algorithms.',
                              textAlign: TextAlign.center,
                              style: AppText.heading.copyWith(
                                fontSize: 32,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Chat with voice notes, reactions, and read receipts — always real, always yours.',
                              textAlign: TextAlign.center,
                              style: AppText.subheading.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const Spacer(flex: 2),
                            // Animated message demo
                            const _MessageDemo(),
                            const Spacer(flex: 3),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageDemo extends StatefulWidget {
  const _MessageDemo();

  @override
  State<_MessageDemo> createState() => _MessageDemoState();
}

class _MessageDemoState extends State<_MessageDemo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _typingController;
  bool _showReply = false;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _typingController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );

    // Sequence: show typing → show messages → reply
    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted && !_reduced) {
        _typingController.repeat();
      }
    });
    Future.delayed(const Duration(seconds: 1), () {
      if (mounted) {
        setState(() => _showReply = true);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Read reduce-motion after mount (MediaQuery is inherited; not in initState).
    if (reduceMotionOf(context)) {
      _reduced = true;
      _typingController.stop();
    }
  }

  @override
  void dispose() {
    _typingController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 280,
      child: Stack(
        alignment: Alignment.bottomRight,
        children: [
          // Messages
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // User message (sent)
              AnimatedMessageBubble(
                text: 'Hey, want to grab coffee later?',
                isSent: true,
                showAvatar: true,
                avatarColor: const Color(0xFFD4FF00),
                showReadReceipt: true,
                animate: !reduceMotionOf(context),
                delay: const Duration(milliseconds: 100),
              ),
              const SizedBox(height: 16),

              // Other's message (received)
              AnimatedMessageBubble(
                text: 'Absolutely! What time works for you?',
                isSent: false,
                showAvatar: true,
                avatarColor: const Color(0xFF64B5F6),
                animate: !reduceMotionOf(context),
                delay: const Duration(milliseconds: 400),
              ),
              const SizedBox(height: 16),

              // Typing indicator
              if (!_showReply)
                Opacity(
                  opacity: _typingController.value,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.mic_rounded,
                        size: 16,
                        color: Theme.of(context).colorScheme.primary
                            .withValues(alpha: 0.7),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Voice note',
                        style: TextStyle(
                          color: Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withValues(alpha: 0.6),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),

              // Reply message
              if (_showReply)
                AnimatedMessageBubble(
                  text: '7pm at the usual spot?',
                  isSent: true,
                  showAvatar: false,
                  animate: !reduceMotionOf(context),
                  delay: const Duration(milliseconds: 300),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
