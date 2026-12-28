import 'package:flutter/material.dart';

import '../theme/bro_visual.dart';
import 'bro_glass_surface.dart';
import 'bro_window_light.dart';

/// Full-bleed, editorial hero for the standalone Chats dashboard.
///
/// The photograph supplies the sense of being together; the glass layer is
/// reserved for useful context and the existing new-conversation destination.
class BroDashboardHero extends StatelessWidget {
  const BroDashboardHero({
    super.key,
    required this.onNewMessage,
    this.compact = false,
  });

  final VoidCallback onNewMessage;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = compact || constraints.maxWidth < 720;
        final height = narrow ? 320.0 : 288.0;
        final content = Padding(
          padding: EdgeInsets.fromLTRB(
            narrow ? BroSpacing.md : BroSpacing.lg,
            narrow ? BroSpacing.md : BroSpacing.lg,
            narrow ? BroSpacing.md : BroSpacing.lg,
            narrow ? 96 : BroSpacing.lg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: BroSpacing.xs,
                    height: 2,
                    color: const Color(0xFFFFE8BD),
                  ),
                  const SizedBox(width: BroSpacing.sm),
                  Text(
                    'YOUR PEOPLE, CLOSER',
                    style: BroType.label(theme).copyWith(
                      color: const Color(0xFFFFF4DE),
                      letterSpacing: 1.4,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: BroSpacing.sm),
              Text(
                narrow
                    ? 'Your people,\nright here.'
                    : 'Make room for\nwhat matters.',
                style: BroType.display(
                  theme,
                  compact: narrow,
                ).copyWith(color: Colors.white),
              ),
              const SizedBox(height: BroSpacing.sm),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Text(
                  'A quiet place for your conversations, plans, and moments.',
                  style: BroType.bodySmall(
                    theme,
                  ).copyWith(color: Colors.white.withValues(alpha: 0.82)),
                ),
              ),
            ],
          ),
        );

        return SizedBox(
          width: double.infinity,
          height: height,
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: Image.asset(
                    'assets/images/bro_hero_landscape.webp',
                    fit: BoxFit.cover,
                    alignment: narrow
                        ? Alignment.center
                        : Alignment.centerRight,
                    filterQuality: FilterQuality.medium,
                    gaplessPlayback: true,
                    excludeFromSemantics: true,
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: narrow
                            ? Alignment.topCenter
                            : Alignment.centerLeft,
                        end: narrow
                            ? Alignment.bottomCenter
                            : Alignment.centerRight,
                        colors: [
                          const Color(0xFF11170F).withValues(alpha: 0.88),
                          const Color(0xFF11170F).withValues(alpha: 0.56),
                          const Color(0xFF11170F).withValues(alpha: 0.12),
                        ],
                        stops: const [0, 0.52, 1],
                      ),
                    ),
                  ),
                ),
                const Positioned.fill(child: BroLightOverlay(intensity: 0.65)),
                if (!narrow)
                  Positioned(
                    right: BroSpacing.lg,
                    bottom: BroSpacing.lg,
                    child: _HeroGlassDetails(onNewMessage: onNewMessage),
                  ),
                if (narrow)
                  Positioned(
                    left: BroSpacing.md,
                    right: BroSpacing.md,
                    bottom: BroSpacing.sm,
                    child: _CompactHeroAction(onNewMessage: onNewMessage),
                  ),
                content,
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HeroGlassDetails extends StatelessWidget {
  const _HeroGlassDetails({required this.onNewMessage});

  final VoidCallback onNewMessage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 248,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            right: BroSpacing.xs,
            top: BroSpacing.xs,
            child: BroGlassSurface(
              borderRadius: BroSpacing.lg,
              opacity: 0.42,
              fallbackOpacity: 0.88,
              enableShadow: false,
              padding: const EdgeInsets.all(BroSpacing.md),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.chat_bubble_outline_rounded,
                    size: 18,
                    color: theme.colorScheme.onSurface,
                  ),
                  const SizedBox(width: BroSpacing.sm),
                  Text(
                    'Conversations, together',
                    style: BroType.caption(
                      theme,
                    ).copyWith(color: theme.colorScheme.onSurface),
                  ),
                ],
              ),
            ),
          ),
          BroGlassSurface(
            borderRadius: BroSpacing.lg,
            opacity: 0.78,
            fallbackOpacity: 0.96,
            padding: const EdgeInsets.all(BroSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Start something good.',
                  style: BroType.sectionTitle(theme).copyWith(fontSize: 18),
                ),
                const SizedBox(height: BroSpacing.xs),
                Text(
                  'Find your people and pick up the conversation.',
                  style: BroType.caption(theme),
                ),
                const SizedBox(height: BroSpacing.sm),
                FilledButton.icon(
                  onPressed: onNewMessage,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: Text('New message', style: BroType.button(theme)),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(BroSpacing.sm),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactHeroAction extends StatelessWidget {
  const _CompactHeroAction({required this.onNewMessage});

  final VoidCallback onNewMessage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return BroGlassSurface(
      borderRadius: BroSpacing.md,
      opacity: 0.76,
      fallbackOpacity: 0.96,
      enableShadow: false,
      padding: const EdgeInsets.fromLTRB(
        BroSpacing.sm,
        BroSpacing.xs,
        BroSpacing.xs,
        BroSpacing.xs,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Your circle is one tap away.',
              style: BroType.caption(
                theme,
              ).copyWith(color: theme.colorScheme.onSurface),
            ),
          ),
          TextButton.icon(
            onPressed: onNewMessage,
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: Text(
              'New message',
              style: BroType.button(theme).copyWith(fontSize: 14),
            ),
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: theme.colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}
