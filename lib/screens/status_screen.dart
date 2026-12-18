import 'package:flutter/material.dart';
import '../../theme/app_colors.dart' as app_colors;

import '../navigation/app_destinations.dart';
import 'package:go_router/go_router.dart';

import '../models/profile.dart';
import '../services/status_feed.dart';
import '../services/supabase.dart';
import '../ui/errors.dart';
import '../ui/states.dart';
import '../ui/motion.dart';
import '../widgets/responsive_app_shell.dart';
import '../widgets/status_ring_avatar.dart';
import '../widgets/feature_nudge.dart';
import '../widgets/cached_image.dart';

String? _statusCurrentUserId() => Supa.currentUser?.id;

class StatusScreen extends StatefulWidget {
  const StatusScreen({
    super.key,
    this.watchStatuses = Supa.watchStatuses,
    this.currentUserId = _statusCurrentUserId,
  });

  /// Injectable for widget tests; production uses the live Supabase stream.
  final Stream<List<StatusPost>> Function() watchStatuses;
  final String? Function() currentUserId;

  @override
  State<StatusScreen> createState() => _StatusScreenState();
}

class _StatusScreenState extends State<StatusScreen> {
  int _token = 0;

  Future<void> _compose(BuildContext context) async {
    final source = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.photo_camera_outlined,
                  color: Theme.of(context).colorScheme.primary),
              title: Text('Camera',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface)),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
            ListTile(
              leading: Icon(Icons.photo_outlined,
                  color: Theme.of(context).colorScheme.primary),
              title: Text('Photo library',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface)),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
            ListTile(
              leading: Icon(Icons.text_fields,
                  color: Theme.of(context).colorScheme.primary),
              title: Text('Text status',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface)),
              onTap: () => Navigator.pop(ctx, 'text'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!context.mounted || source == null) return;
    context.push('/status/new?source=$source');
  }

  @override
  Widget build(BuildContext context) {
    final content = StreamBuilder<List<StatusPost>>(
      key: ValueKey(_token),
      stream: widget.watchStatuses(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const ListSkeleton(label: 'Loading statuses');
        }
        if (snapshot.hasError) {
          return AppErrorState(
            title: "Statuses didn't load",
            detail: friendlyErrorMessage(snapshot.error,
                fallback: kLoadFailedDetail),
            onRetry: () => setState(() => _token++),
          );
        }
        final me = widget.currentUserId() ?? '';
        final threads = groupStatusFeed(snapshot.data ?? [], me);
        StatusThread? mine;
        for (final thread in threads) {
          if (thread.userId == me) {
            mine = thread;
            break;
          }
        }
        final others = threads.where((t) => t.userId != me).toList();
        return RefreshIndicator(
          color: Theme.of(context).colorScheme.primary,
          backgroundColor: Theme.of(context).colorScheme.surface,
          onRefresh: () async {
            setState(() => _token++);
            await Future<void>.delayed(const Duration(milliseconds: 400));
          },
          child: LayoutBuilder(builder: (context, constraints) {
            final tiles = <Widget>[
              FadeSlideIn(
                index: 0,
                child: PressScale(
                  scaleFactor: 0.98,
                  child: _MyStatusTile(thread: mine),
                ),
              ),
              for (int i = 0; i < others.length; i++)
                FadeSlideIn(
                  index: (i + 1).clamp(0, 8),
                  child: PressScale(
                    scaleFactor: 0.98,
                    child: _PeerStatusTile(
                      thread: others[i],
                      userIds: others.map((t) => t.userId).toList(),
                    ),
                  ),
                ),
            ];
            if (constraints.maxWidth >= app_colors.desktopBreakpoint) {
              return GridView.builder(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                itemCount: tiles.length,
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 360,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 3.2,
                ),
                itemBuilder: (_, index) => tiles[index],
              );
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 96),
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(8, 4, 8, 4),
                  child: FeatureNudge(
                    flagKey: 'status',
                    title: 'Share a moment',
                    body:
                        'Post a photo or thought that stays for hours — friends see it in your ring.',
                    actionLabel: 'Post a status',
                    actionRoute: '/status/new?source=gallery',
                    icon: Icons.slow_motion_video_outlined,
                  ),
                ),
                tiles[0],
                if (others.isEmpty)
                  Padding(
                    padding: EdgeInsets.fromLTRB(28, 48, 28, 24),
                    child: Column(
                      children: [
                        Icon(Icons.slow_motion_video_outlined,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                            size: 48),
                        SizedBox(height: 14),
                        Text('No updates yet',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.onSurface,
                                fontSize: 17,
                                fontWeight: FontWeight.w600)),
                        SizedBox(height: 8),
                        Text(
                          'When contacts share a photo or a thought, it shows up here for $statusLifetimeHours hours.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                              fontSize: 13,
                              height: 1.4),
                        ),
                      ],
                    ),
                  )
                else ...[
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 20, 16, 8),
                    child: Text('Recent updates',
                        style: TextStyle(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4)),
                  ),
                  for (int i = 1; i < tiles.length; i++) tiles[i],
                ],
              ],
            );
          }),
        );
      },
    );

    return ResponsiveAppShell(
      title: 'Status',
      subtitle: 'Share a moment with your people',
      navIndex: AppNav.status,
      body: content,
      floatingActionButton: FloatingActionButton(
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Theme.of(context).colorScheme.onPrimary,
        tooltip: 'New status',
        elevation: 4,
        onPressed: () => _compose(context),
        child: const Icon(Icons.camera_alt_outlined),
      ),
    );
  }
}

class _MyStatusTile extends StatelessWidget {
  const _MyStatusTile({this.thread});
  final StatusThread? thread;

  @override
  Widget build(BuildContext context) {
    final post = thread?.latest;
    final has = thread != null && thread!.count > 0;
    return ListTile(
      onTap: has
          ? () => context.push('/status/view/${Supa.currentUser!.id}')
          : () => context.push('/status/new'),
      leading: StatusRingAvatar(
        size: 52,
        active: has,
        child: _MiniAvatar(
          name: post?.userInitial ?? 'Me',
          url: post?.userAvatarUrl,
          size: 52,
        ),
      ),
      title: Text('My status',
          style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w700)),
      subtitle: Text(
        has
            ? '${thread!.count} update${thread!.count == 1 ? '' : 's'} · ${statusTimeAgo(post!.createdAt, DateTime.now())} · ${statusTimeLeft(post.expiresAt, DateTime.now())}'
            : 'Tap to share a photo or a thought',
        style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 13),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (has)
            IconButton(
              tooltip: 'View insights',
              onPressed: () => context.push(
                '/status/insights/${post!.id}?owner=${Uri.encodeComponent(Supa.currentUser!.id)}',
              ),
              icon: Icon(Icons.analytics_outlined,
                  color: Theme.of(context).colorScheme.primary),
            ),
          IconButton(
            tooltip: 'New status',
            onPressed: () => context.push('/status/new?source=text'),
            icon: Icon(Icons.add_circle_outline,
                color: Theme.of(context).colorScheme.primary),
          ),
        ],
      ),
    );
  }
}

class _PeerStatusTile extends StatelessWidget {
  const _PeerStatusTile({required this.thread, required this.userIds});
  final StatusThread thread;
  final List<String> userIds;

  @override
  Widget build(BuildContext context) {
    final post = thread.latest;
    return ListTile(
      onTap: () => context.push(
        '/status/view/${thread.userId}',
        extra: userIds,
      ),
      leading: StatusRingAvatar(
        size: 52,
        child: _MiniAvatar(
          name: post.userInitial,
          url: post.userAvatarUrl,
          size: 52,
        ),
      ),
      title: Text(post.userLabel,
          style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w600)),
      subtitle: Text(
        '${statusTimeAgo(post.createdAt, DateTime.now())} · ${statusPrivacyLabel(post.privacy)}',
        style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 13),
      ),
    );
  }
}

class _MiniAvatar extends StatelessWidget {
  const _MiniAvatar({required this.name, this.url, required this.size});
  final String name;
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        shape: BoxShape.circle,
      ),
      child: url == null || url!.isEmpty
          ? Text(name.toUpperCase(),
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontSize: size * 0.36,
                  fontWeight: FontWeight.w700))
          : ClipOval(
              child: CachedImage(
                  url: url!,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  errorWidget: Center(
                      child: Text(name.toUpperCase(),
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface,
                              fontSize: size * 0.36,
                              fontWeight: FontWeight.w700))))),
    );
  }
}
