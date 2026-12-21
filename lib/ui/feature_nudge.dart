import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../services/onboarding_flags.dart';
import '../theme/app_colors.dart' as app_colors;

/// Dismissible, theme-aware feature discovery card.
///
/// Single implementation used by the status and calls screens (the
/// conversation list has its own lighter variant with its own persistence
/// contract). Soft primary-container tint, one-line icon, readable title/body,
/// and a proper 48px touch target for the dismiss button.
class FeatureNudge extends StatefulWidget {
  const FeatureNudge({
    super.key,
    required this.flagKey, // One of: 'status', 'calls', 'discover'
    required this.title,
    required this.body,
    this.actionLabel,
    this.actionRoute,
    this.icon = Icons.lightbulb_outline_rounded,
    this.dismissible = true,
  });

  final String flagKey;
  final String title;
  final String body;
  final String? actionLabel;
  final String? actionRoute;
  final IconData icon;
  final bool dismissible;

  @override
  State<FeatureNudge> createState() => _FeatureNudgeState();
}

class _FeatureNudgeState extends State<FeatureNudge> {
  bool _visible = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _checkShouldShow();
  }

  Future<void> _checkShouldShow() async {
    bool seen = false;
    switch (widget.flagKey) {
      case 'status':
        seen = await OnboardingFlags.hasSeenStatusNudge();
        break;
      case 'calls':
        seen = await OnboardingFlags.hasSeenCallsNudge();
        break;
      case 'discover':
        seen = await OnboardingFlags.hasSeenDiscoverNudge();
        break;
    }
    if (mounted) {
      setState(() {
        _visible = !seen;
        _loading = false;
      });
    }
  }

  Future<void> _markSeen() async {
    switch (widget.flagKey) {
      case 'status':
        await OnboardingFlags.markStatusNudgeSeen();
        break;
      case 'calls':
        await OnboardingFlags.markCallsNudgeSeen();
        break;
      case 'discover':
        await OnboardingFlags.markDiscoverNudgeSeen();
        break;
    }
  }

  Future<void> _dismiss() async {
    await _markSeen();
    if (mounted) {
      setState(() => _visible = false);
    }
  }

  Future<void> _handleAction() async {
    await _markSeen();
    if (widget.actionRoute != null && mounted) {
      context.go(widget.actionRoute!);
    }
    if (mounted) {
      setState(() => _visible = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || !_visible) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;

    return Dismissible(
      key: ValueKey('nudge_${widget.flagKey}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => _dismiss(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Icon(Icons.close_rounded, color: scheme.onErrorContainer),
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
        decoration: BoxDecoration(
          color: scheme.primaryContainer.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(app_colors.componentRadius(context)),
          border: Border.all(
            color: scheme.primary.withValues(alpha: 0.24),
            width: 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(widget.icon, color: scheme.primary, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.body,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            if (widget.actionLabel != null)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: TextButton(
                  onPressed: _handleAction,
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.primary,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(widget.actionLabel!,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              ),
            if (widget.dismissible)
              IconButton(
                icon: Icon(Icons.close_rounded,
                    size: 18, color: scheme.onSurfaceVariant),
                onPressed: _dismiss,
                tooltip: 'Dismiss',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              ),
          ],
        ),
      ),
    );
  }
}

/// One-time nudge that suggests creating groups from onboarding selections.
///
/// Kept separate from [FeatureNudge] because it owns its suggestion list and
/// its own "seen" flag, but uses the same surface treatment.
class StarterGroupBanner extends StatefulWidget {
  const StarterGroupBanner({
    super.key,
    required this.onCreateGroup,
    this.maxGroups = 3,
  });

  final Future<void> Function(String name, String description)? onCreateGroup;
  final int maxGroups;

  @override
  State<StarterGroupBanner> createState() => _StarterGroupBannerState();
}

class _StarterGroupBannerState extends State<StarterGroupBanner> {
  bool _visible = true;
  bool _loading = true;
  List<StarterGroupSuggestion> _suggestions = const [];

  @override
  void initState() {
    super.initState();
    _loadSuggestions();
  }

  Future<void> _loadSuggestions() async {
    final suggestions = await OnboardingFlags.getStarterGroupSuggestions();
    if (mounted) {
      setState(() {
        _suggestions = suggestions.take(widget.maxGroups).toList();
        _visible = _suggestions.isNotEmpty;
        _loading = false;
      });
    }
  }

  Future<void> _createGroup(StarterGroupSuggestion s) async {
    await widget.onCreateGroup?.call(s.name, s.description);
    await OnboardingFlags.markStarterGroupsSeen();
    if (mounted) {
      setState(() => _visible = false);
    }
  }

  Future<void> _dismiss() async {
    await OnboardingFlags.markStarterGroupsSeen();
    if (mounted) {
      setState(() => _visible = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || !_visible || _suggestions.isEmpty) {
      return const SizedBox.shrink();
    }

    final scheme = Theme.of(context).colorScheme;

    return Dismissible(
      key: const ValueKey('starter_group_banner'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => _dismiss(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Icon(Icons.close_rounded, color: scheme.onErrorContainer),
      ),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: scheme.primaryContainer.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: scheme.primary.withValues(alpha: 0.24),
            width: 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.group_add_rounded,
                      color: scheme.primary, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Create your first groups',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Based on your interests, tap to create:',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded,
                      size: 18, color: scheme.onSurfaceVariant),
                  tooltip: 'Dismiss',
                  onPressed: _dismiss,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _suggestions.map((s) {
                return FilledButton.tonalIcon(
                  onPressed: () => _createGroup(s),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: Text(s.name,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  style: FilledButton.styleFrom(
                    backgroundColor: scheme.surfaceContainerHighest,
                    foregroundColor: scheme.onSurface,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    shape: const StadiumBorder(),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}