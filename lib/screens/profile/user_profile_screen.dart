import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../services/supabase.dart';
import '../../services/social_connections.dart';
import '../../services/presence.dart';
import '../../models/profile.dart';
import '../../models/profile_theme.dart';
import '../../models/avatar_config.dart';
import '../../models/game_profile.dart';
import '../../followers_following_screen.dart';
import '../../widgets/digital_avatar.dart';
import '../chat/widgets/avatar.dart';
import '../../ui/states.dart';
import '../../widgets/cached_image.dart';
import '../../widgets/bro_ambient_background.dart';
import '../../widgets/bro_glass_surface.dart';
import '../../widgets/notification_action.dart';
import '../../navigation/navigation_controller.dart';
import '../../posts/screens/profile_post_grid.dart';
import '../../widgets/social_sections.dart';

Color _profileThemeColor(ProfileTheme theme) {
  final value = theme.colorHex;
  if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(value)) {
    return const Color(0xFFD4FF00);
  }
  return Color(int.parse('FF${value.substring(1)}', radix: 16));
}

class UserProfileScreen extends StatefulWidget {
  const UserProfileScreen({super.key, required this.userId});
  final String userId;

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  Profile? _profile;
  AvatarConfig? _digitalAvatar;
  bool _loading = true;
  bool _profileNotFound = false;
  bool _isFollowing = false;
  bool _followPending = false;
  int _followersCount = 0;
  int _followingCount = 0;
  bool _followLoading = false;
  String? _error;
  bool _followsYou = false;
  int _mutualCount = 0;
  int _sharedGroupsCount = 0;
  final List<MutualConnection> _mutualConnections = <MutualConnection>[];
  final List<SharedGroup> _sharedGroups = <SharedGroup>[];

  bool get _isSelf => Supa.currentUser?.id == widget.userId;

  @override
  void initState() {
    super.initState();
    Presence.focus(widget.userId);
    _load();
  }

  @override
  void dispose() {
    Presence.unfocus(widget.userId);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _profileNotFound = false;
    });
    try {
      final profile = await Supa.getProfile(widget.userId);
      if (!mounted) return;
      if (profile == null) {
        setState(() {
          _profileNotFound = true;
          _loading = false;
        });
        return;
      }
      // Start every independent read before awaiting any of them. Relationship
      // and social lookups are best-effort: a failure there must not block the
      // profile itself.
      final followersFuture = Supa.getFollowersCount(widget.userId);
      final followingFuture = Supa.getFollowingCount(widget.userId);
      final avatarFuture = _safeDigitalAvatar(widget.userId);
      final relationshipFuture = _isSelf ? null : _loadRelationships();
      final socialFuture = _isSelf ? null : _loadSocial();

      final followersResult = await followersFuture;
      final followingResult = await followingFuture;
      final avatar = await avatarFuture;
      final relationships = await relationshipFuture;
      final social = await socialFuture;
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _isFollowing = relationships?.following ?? false;
        _followPending = relationships?.pending ?? false;
        _followsYou = relationships?.info?.followsOwner ?? false;
        _followersCount =
            followersResult.isOk ? followersResult.value : -1;
        _followingCount =
            followingResult.isOk ? followingResult.value : -1;
        _digitalAvatar = avatar;
        _mutualCount = social?.mutualCount ?? 0;
        _mutualConnections
          ..clear()
          ..addAll(social?.mutual ?? const <MutualConnection>[]);
        _sharedGroupsCount = social?.groupsCount ?? 0;
        _sharedGroups
          ..clear()
          ..addAll(social?.groups ?? const <SharedGroup>[]);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = "We couldn't open this profile right now.";
          _loading = false;
        });
      }
    }
  }

  Future<AvatarConfig?> _safeDigitalAvatar(String uid) async {
    try {
      return await Supa.getDigitalAvatarConfig(uid);
    } catch (_) {
      return null;
    }
  }

  Future<_ProfileRelationships> _loadRelationships() async {
    try {
      final results = await Future.wait([
        Supa.isFollowing(widget.userId),
        Supa.hasPendingFollowRequest(widget.userId),
        SocialConnections.getFollowStates(widget.userId, [widget.userId]),
      ]);
      return _ProfileRelationships(
        following: results[0] as bool,
        pending: results[1] as bool,
        info: (results[2] as Map<String, FollowStateInfo>)[widget.userId],
      );
    } catch (_) {
      return const _ProfileRelationships();
    }
  }

  Future<_ProfileSocial> _loadSocial() async {
    try {
      final results = await Future.wait([
        SocialConnections.countMutualConnections(widget.userId),
        SocialConnections.getMutualConnections(widget.userId),
        SocialConnections.countSharedGroups(widget.userId),
        SocialConnections.getSharedGroups(widget.userId),
      ]);
      return _ProfileSocial(
        mutualCount: results[0] as int,
        mutual: results[1] as List<MutualConnection>,
        groupsCount: results[2] as int,
        groups: results[3] as List<SharedGroup>,
      );
    } catch (_) {
      // Social sections are supplementary; keep the profile usable offline.
      return const _ProfileSocial();
    }
  }

  Future<void> _toggleFollow() async {
    setState(() => _followLoading = true);
    try {
      final newFollow = !_isFollowing && !_followPending;
      final wasFollowing = _isFollowing;
      // The server decides whether this is an approved follow or a pending
      // request (private account) and returns the resulting state.
      final result = await SocialConnections.setFollow(widget.userId, newFollow);
      if (!mounted) return;
      setState(() {
        _isFollowing = result.isFollowing;
        _followPending = result.isRequested;
        if (newFollow && result.isFollowing) {
          _followersCount = _followersCount < 0 ? 1 : _followersCount + 1;
        } else if (!newFollow && result.isEmpty && wasFollowing) {
          // Cancelling a pending request must not change the follower count.
          _followersCount = _followersCount > 0 ? _followersCount - 1 : 0;
        }
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text("We couldn't update that follow. Please try again."),
          behavior: SnackBarBehavior.floating,
        ));
      }
    } finally {
      if (mounted) setState(() => _followLoading = false);
    }
  }

  Future<void> _openDM() async {
    try {
      final conv = await Supa.getOrCreateDM(widget.userId);
      if (mounted) NavigationController.openChat(context, conv.id, extra: _profile);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text("We couldn't open that chat. Please try again."),
          behavior: SnackBarBehavior.floating,
        ));
      }
    }
  }

  void _onMutualFollowChanged(
      String userId, FollowState before, FollowState after) {
    if (!mounted) return;
    setState(() {
      if (before == FollowState.following && after != FollowState.following) {
        _mutualConnections.removeWhere((item) => item.profile.id == userId);
        _mutualCount = _mutualCount > 0 ? _mutualCount - 1 : 0;
      } else if (before != FollowState.following &&
          after == FollowState.following) {
        _mutualCount += 1;
      }
    });
  }

  void _openSharedGroup(SharedGroup group) {
    context.push('/groups/${group.id}');
  }

  void _showFollowersSheet({required bool startOnFollowing}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FollowersFollowingScreen(
          userId: widget.userId,
          initialTab: startOnFollowing ? 1 : 0,
          onOpenProfile: (uid) => context.push('/profile/$uid'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BroAmbientBackground(
      screenType: BroAmbientScreenType.neutral,
      child: Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        flexibleSpace: const BroGlassSurface(borderRadius: 0, borderWidth: 0,
          blurSigma: 8, enableShadow: false),
        actions: const [NotificationAction()],
        elevation: 0,
        leading: BackButton(color: Theme.of(context).colorScheme.onSurface,
          onPressed: () => NavigationController.backTo(context, '/conversations')),
        title: (_profileNotFound || _error != null || _profile == null)
            ? null
            : Text(
                _profile!.label,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                    fontSize: 17),
              ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _profileNotFound
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.person_off_outlined,
                          size: 48,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant),
                      const SizedBox(height: 12),
                      Text('Profile not found',
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface,
                              fontSize: 15)),
                      const SizedBox(height: 16),
                      FilledButton(
                          onPressed: _load, child: const Text('Try again')),
                    ],
                  ),
                )
              : _error != null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.error_outline,
                              size: 48,
                              color: Theme.of(context).colorScheme.error),
                          const SizedBox(height: 12),
                          Text(_error!,
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                  fontSize: 15)),
                          const SizedBox(height: 16),
                          FilledButton(
                              onPressed: _load, child: const Text('Try again')),
                        ],
                      ),
                    )
                  : _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    final profile = _profile!;
    final isMe = _isSelf;
    final themeColor = _profileThemeColor(profile.theme);
    final avatarUrl = profile.avatarUrl;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (profile.theme.coverImagePath != null) ...[
            const SizedBox(height: 12),
            Container(
              height: 176,
              width: double.infinity,
              margin: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                image: DecorationImage(
                  image: cachedImageProvider(
                      Supa.profileMediaUrl(profile.theme.coverImagePath!)),
                  fit: BoxFit.cover,
                  colorFilter: ColorFilter.mode(
                      Colors.black.withValues(alpha: 0.2), BlendMode.darken),
                ),
                border: Border.all(color: themeColor.withValues(alpha: 0.55)),
              ),
            ),
          ],
          // ── Avatar & name ──────────────────────────────────────────────
          const SizedBox(height: 28),
          Center(
            child: Stack(
              children: [
                if (_digitalAvatar?.enabled ?? false)
                  DigitalAvatar(
                    config: _digitalAvatar!,
                    size: 104,
                  )
                else
                  Avatar(
                    name: profile.peerInitial,
                    url: avatarUrl,
                    digitalConfig: _digitalAvatar ?? profile.avatarConfig,
                    size: 92,
                  ),
                // Subtle glow ring
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: themeColor.withValues(alpha: 0.55),
                          width: 2.5,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            profile.label,
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 22,
                fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            '@${profile.username}',
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 14),
          ),
          if (!isMe && (profile.isPrivate || _followsYou)) ...[
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              children: [
                if (profile.isPrivate)
                  _ProfileBadge(
                    icon: Icons.lock_outline,
                    label: 'Private account',
                  ),
                if (_followsYou)
                  _ProfileBadge(
                    icon: Icons.person_add_alt_1_outlined,
                    label: 'Follows you',
                  ),
              ],
            ),
          ],
          if (profile.statusMessage != null) ...[
            const SizedBox(height: 6),
            Text(
              profile.statusMessage!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.tertiary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (!isMe) ...[
            const SizedBox(height: 6),
            ValueListenableBuilder<int>(
              valueListenable: Presence.watchPeerVersion(profile.id),
              builder: (_, __, ___) {
                final presence = Presence.label(profile.id);
                if (presence == null) return const SizedBox.shrink();
                final online = Presence.isOnline(profile.id);
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      margin: const EdgeInsets.only(right: 5),
                      decoration: BoxDecoration(
                        color: online
                            ? Theme.of(context).colorScheme.tertiary
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                        shape: BoxShape.circle,
                        boxShadow: online
                            ? [
                                BoxShadow(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .tertiary
                                      .withValues(alpha: 0.5),
                                  blurRadius: 4,
                                ),
                              ]
                            : null,
                      ),
                    ),
                    Text(
                      presence,
                      style: TextStyle(
                        color: online
                            ? Theme.of(context).colorScheme.tertiary
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
          _GamePresenceCard(profile: profile),
          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 8),

          // ── Follower / following counts ─────────────────────────────────
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _ProfileStatChip(
                label: 'Followers',
                count: _followersCount,
                onTap: () => _showFollowersSheet(startOnFollowing: false),
              ),
              const SizedBox(width: 24),
              _ProfileStatChip(
                label: 'Following',
                count: _followingCount,
                onTap: () => _showFollowersSheet(startOnFollowing: true),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // ── Action buttons (only for other users) ───────────────────────
          if (!isMe) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: _followPending
                            ? Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest
                            : (_isFollowing
                                ? Theme.of(context)
                                    .colorScheme
                                    .surfaceContainerHighest
                                : Theme.of(context).colorScheme.primary),
                        foregroundColor: _followPending || _isFollowing
                            ? Theme.of(context).colorScheme.onSurface
                            : Theme.of(context).colorScheme.onPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: _followLoading ? null : _toggleFollow,
                      icon: _followLoading
                          ? BroSpinner(
                              size: 16,
                              color: _isFollowing || _followPending
                                  ? Theme.of(context).colorScheme.onSurface
                                  : Theme.of(context).colorScheme.onPrimary,
                            )
                          : Icon(
                              _followPending
                                  ? Icons.hourglass_top_outlined
                                  : (_isFollowing
                                      ? Icons.person_remove_outlined
                                      : Icons.person_add_outlined),
                              size: 18,
                            ),
                      label: Text(
                        _followPending
                            ? 'Requested'
                            : (_isFollowing ? 'Unfollow' : 'Follow'),
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor:
                            Theme.of(context).colorScheme.onSurface,
                        side: BorderSide(
                            color: Theme.of(context).colorScheme.outline),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: _openDM,
                      icon: const Icon(Icons.chat_bubble_outline, size: 18),
                      label: const Text('Message',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],

          // ── Social context (only for other users) ─────────────────────────
          if (!isMe && (_mutualCount > 0 || _sharedGroupsCount > 0)) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_mutualCount > 0 && _mutualConnections.isNotEmpty)
                    MutualConnectionsSection(
                      connections: _mutualConnections,
                      totalCount: _mutualCount,
                      onOpenProfile: (uid) => context.push('/profile/$uid'),
                      onFollowChanged: _onMutualFollowChanged,
                    ),
                  if (_mutualCount > 0 &&
                      _mutualConnections.isNotEmpty &&
                      _sharedGroupsCount > 0 &&
                      _sharedGroups.isNotEmpty)
                    const SizedBox(height: 22),
                  if (_sharedGroupsCount > 0 && _sharedGroups.isNotEmpty)
                    SharedGroupsSection(
                      groups: _sharedGroups,
                      totalCount: _sharedGroupsCount,
                      onOpenGroup: _openSharedGroup,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],

          if (isMe) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: FilledButton.icon(
                onPressed: () => context.push('/settings/profile'),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Edit profile'),
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],

          const Divider(height: 1),
          const SizedBox(height: 16),
          ProfilePostsGrid(userId: profile.id, isMe: isMe),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

class _GamePresenceCard extends StatelessWidget {
  const _GamePresenceCard({required this.profile});
  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final gamePlatform = profile.gamePlatform;
    final gameUsername = profile.gameUsername ?? '';
    final gameStatus = profile.gameStatus ?? '';
    final gameVisibility = profile.gameVisibility;

    if (gamePlatform == null || gameUsername.isEmpty) {
      return const SizedBox.shrink();
    }

    final platformLabel = gamePlatformLabel(gamePlatform) ?? gamePlatform;
    final isPlaying = gameStatus.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color:
                  Theme.of(context).colorScheme.outline.withValues(alpha: 0.3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Gaming',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    platformLabel,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '@$gameUsername',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 14,
              ),
            ),
            if (isPlaying) ...[
              const SizedBox(height: 4),
              Text(
                'Playing: $gameStatus',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'Visible to: ${gameVisibility == 'everyone' ? 'Everyone' : gameVisibility == 'contacts' ? 'Contacts' : 'Nobody'}',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileStatChip extends StatelessWidget {
  const _ProfileStatChip({
    required this.label,
    required this.count,
    this.onTap,
  });
  final String label;
  final int count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            children: [
              Text(
                count >= 0 ? count.toString() : '—',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      );
}

class _ProfileBadge extends StatelessWidget {
  const _ProfileBadge({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: scheme.outline.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: scheme.onSurfaceVariant),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileRelationships {
  const _ProfileRelationships({
    this.following = false,
    this.pending = false,
    this.info,
  });

  final bool following;
  final bool pending;
  final FollowStateInfo? info;
}

class _ProfileSocial {
  const _ProfileSocial({
    this.mutualCount = 0,
    this.mutual = const <MutualConnection>[],
    this.groupsCount = 0,
    this.groups = const <SharedGroup>[],
  });

  final int mutualCount;
  final List<MutualConnection> mutual;
  final int groupsCount;
  final List<SharedGroup> groups;
}
