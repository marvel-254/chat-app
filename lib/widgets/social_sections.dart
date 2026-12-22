// Profile social sections: mutual connections and shared groups.
//
// Pure presentation widgets with injected data so they can be tested without
// a backend. The profile screen owns loading and error handling.

import 'package:flutter/material.dart';

import '../services/groups.dart';
import '../services/social_connections.dart';
import '../screens/chat/widgets/avatar.dart';
import '../ui/motion.dart';
import 'follow_button.dart';

class SocialSectionHeader extends StatelessWidget {
  const SocialSectionHeader({
    super.key,
    required this.icon,
    required this.title,
    required this.count,
    this.action,
  });

  final IconData icon;
  final String title;
  final int count;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 18, color: scheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: scheme.onSurface,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Text(
          formatSocialCount(count),
          style: TextStyle(
            color: scheme.onSurfaceVariant,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (action != null) ...[
          const SizedBox(width: 4),
          action!,
        ],
      ],
    );
  }
}

/// A row of overlapping mutual-connection avatars plus a short explanation.
/// Tapping opens a sheet with the full list and per-person follow actions.
class MutualConnectionsSection extends StatelessWidget {
  const MutualConnectionsSection({
    super.key,
    required this.connections,
    required this.totalCount,
    required this.onOpenProfile,
    this.onFollowChanged,
  });

  final List<MutualConnection> connections;
  final int totalCount;
  final void Function(String userId) onOpenProfile;
  final void Function(String userId, FollowState before, FollowState after)?
      onFollowChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = connections.take(5).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SocialSectionHeader(
          icon: Icons.handshake_outlined,
          title: 'Mutual connections',
          count: totalCount,
          action: TextButton(
            onPressed: () => _openSheet(context),
            child: const Text('View all'),
          ),
        ),
        const SizedBox(height: 12),
        PressScale(
          onTap: () => _openSheet(context),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: scheme.outline.withValues(alpha: 0.25),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 34 * shown.length.toDouble() + 8,
                  height: 34,
                  child: Stack(
                    children: [
                      for (var i = 0; i < shown.length; i++)
                        Positioned(
                          left: i * 34.0,
                          child: Avatar(
                            name: shown[i].profile.peerInitial,
                            url: shown[i].profile.avatarUrl,
                            digitalConfig: shown[i].profile.avatarConfig,
                            size: 34,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    totalCount == 1
                        ? '1 person you both follow'
                        : '$totalCount people you both follow',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _openSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        minChildSize: 0.35,
        maxChildSize: 0.92,
        builder: (_, controller) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: SocialSectionHeader(
                icon: Icons.handshake_outlined,
                title: 'Mutual connections',
                count: totalCount,
              ),
            ),
            Expanded(
              child: ListView.separated(
                controller: controller,
                itemCount: connections.length,
                separatorBuilder: (_, __) => Divider(
                  height: 1,
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
                itemBuilder: (context, index) {
                  final item = connections[index];
                  return FadeSlideIn(
                    index: index,
                    child: _MutualTile(
                      item: item,
                      onOpenProfile: onOpenProfile,
                      onFollowChanged: onFollowChanged,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MutualTile extends StatelessWidget {
  const _MutualTile({
    required this.item,
    required this.onOpenProfile,
    this.onFollowChanged,
  });

  final MutualConnection item;
  final void Function(String userId) onOpenProfile;
  final void Function(String userId, FollowState before, FollowState after)?
      onFollowChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final badge = item.badge;
    return InkWell(
      onTap: () {
        Navigator.of(context).pop();
        onOpenProfile(item.profile.id);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          children: [
            Avatar(
              name: item.profile.peerInitial,
              url: item.profile.avatarUrl,
              digitalConfig: item.profile.avatarConfig,
              size: 44,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.profile.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: scheme.onSurface,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Text(
                        '@${item.profile.username}',
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badge,
                            style: TextStyle(
                              color: scheme.primary,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FollowButton(
              userId: item.profile.id,
              initialState: item.isFollowing
                  ? FollowState.following
                  : FollowState.none,
              followsYou: item.isFollower,
              compact: true,
              onChanged: (before, after) =>
                  onFollowChanged?.call(item.profile.id, before, after),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared groups the viewer is already a member of. No member lists or
/// non-shared groups are rendered here.
class SharedGroupsSection extends StatelessWidget {
  const SharedGroupsSection({
    super.key,
    required this.groups,
    required this.totalCount,
    required this.onOpenGroup,
  });

  final List<SharedGroup> groups;
  final int totalCount;
  final void Function(SharedGroup group) onOpenGroup;

  @override
  Widget build(BuildContext context) {
    final shown = groups.take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SocialSectionHeader(
          icon: Icons.forum_outlined,
          title: 'Shared groups',
          count: totalCount,
          action: totalCount > shown.length
              ? TextButton(
                  onPressed: () => _openSheet(context),
                  child: const Text('See all'),
                )
              : null,
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < shown.length; i++) ...[
          FadeSlideIn(
            index: i,
            child: _SharedGroupCard(
              group: shown[i],
              onTap: () => onOpenGroup(shown[i]),
            ),
          ),
          if (i < shown.length - 1) const SizedBox(height: 8),
        ],
      ],
    );
  }

  void _openSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SocialSectionHeader(
                icon: Icons.forum_outlined,
                title: 'Shared groups',
                count: totalCount,
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: groups.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) => _SharedGroupCard(
                    group: groups[index],
                    onTap: () {
                      Navigator.of(context).pop();
                      onOpenGroup(groups[index]);
                    },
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

class _SharedGroupCard extends StatelessWidget {
  const _SharedGroupCard({required this.group, required this.onTap});

  final SharedGroup group;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final avatarUrl = Groups.avatarUrl(group.avatarPath);
    return PressScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scheme.outline.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 44,
                height: 44,
                child: avatarUrl == null
                    ? Container(
                        color: scheme.primary.withValues(alpha: 0.12),
                        child: Icon(
                          Icons.groups_rounded,
                          color: scheme.primary,
                          size: 22,
                        ),
                      )
                    : Image.network(
                        avatarUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          color: scheme.primary.withValues(alpha: 0.12),
                          child: Icon(Icons.groups_rounded,
                              color: scheme.primary, size: 22),
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: scheme.onSurface,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    group.description?.trim().isNotEmpty == true
                        ? group.description!.trim()
                        : group.memberCountLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              group.memberCountLabel,
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontSize: 11,
              ),
            ),
            Icon(Icons.chevron_right_rounded,
                size: 18, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}
