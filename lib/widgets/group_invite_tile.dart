import 'package:flutter/material.dart';

import '../models/group.dart';
import '../services/groups.dart';
import '../theme/app_colors.dart' as app_colors;
import '../ui/bro_components.dart';
import 'cached_image.dart';

/// A pending group-invitation card.
///
/// Uses the theme's surface/outline tokens so it stays readable in light mode
/// and high contrast, and exposes real 48px touch targets for both actions.
class GroupInviteTile extends StatelessWidget {
  const GroupInviteTile({
    super.key,
    required this.invite,
    required this.onAccept,
    required this.onDecline,
  });

  final GroupInvite invite;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final avatarUrl = Groups.avatarUrl(invite.avatarPath);
    final radius = app_colors.componentRadius(context);
    final initial = invite.groupName.isNotEmpty
        ? invite.groupName[0].toUpperCase()
        : 'G';

    return Container(
      key: ValueKey(invite.id),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.8)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: avatarUrl == null
                ? Center(
                    child: Text(
                      initial,
                      style: TextStyle(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                      ),
                    ),
                  )
                : ClipOval(
                    child: CachedImage(
                      url: avatarUrl,
                      width: 48,
                      height: 48,
                      fit: BoxFit.cover,
                      errorWidget: Center(
                        child: Text(
                          initial,
                          style: TextStyle(
                            color: scheme.primary,
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  invite.groupName,
                  style: BroComponents.primary(Theme.of(context)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  'From ${invite.inviterName}',
                  style: BroComponents.secondary(Theme.of(context)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 40),
            child: TextButton(
              onPressed: onDecline,
              child: const Text('Decline'),
            ),
          ),
          FilledButton(
            onPressed: onAccept,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              minimumSize: const Size(64, 40),
            ),
            child: const Text('Join'),
          ),
        ],
      ),
    );
  }
}