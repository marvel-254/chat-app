import 'package:flutter/material.dart';

import '../models/group.dart';
import '../services/groups.dart';
import '../theme/app_colors.dart' as app_colors;
import 'cached_image.dart';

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
    final avatarUrl = Groups.avatarUrl(invite.avatarPath);
    return ListTile(
      key: ValueKey(invite.id),
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: app_colors.P.surfaceHigh,
        foregroundColor: app_colors.P.primary,
        backgroundImage:
            avatarUrl == null ? null : cachedImageProvider(avatarUrl),
        child: avatarUrl == null
            ? Text(invite.groupName.isNotEmpty
                ? invite.groupName[0].toUpperCase()
                : 'G')
            : null,
      ),
      title: Text(invite.groupName,
          style: const TextStyle(color: app_colors.P.text)),
      subtitle: Text('From ${invite.inviterName}',
          style: const TextStyle(color: app_colors.P.muted, fontSize: 12)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(onPressed: onDecline, child: const Text('Decline')),
          FilledButton(onPressed: onAccept, child: const Text('Join')),
        ],
      ),
    );
  }
}
