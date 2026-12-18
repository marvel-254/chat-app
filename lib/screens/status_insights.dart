import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_colors.dart' as app_colors;
import '../models/profile.dart';
import '../services/supabase.dart';
import '../services/status_reactions.dart';
import '../ui/errors.dart';
import '../ui/states.dart';
import '../navigation/app_destinations.dart';
import '../widgets/responsive_app_shell.dart';
import '../widgets/cached_image.dart';

class StatusInsightsScreen extends StatefulWidget {
  const StatusInsightsScreen({
    super.key,
    required this.statusId,
    this.ownerUserId,
    this.currentUserId = _defaultCurrentUserId,
    this.loadViewCount = Supa.getStatusViewCount,
    this.loadViewers = Supa.getStatusViewers,
    this.loadReactions = StatusReactionsService.getReactionsGrouped,
  });

  final String statusId;
  final String? ownerUserId;
  final String? Function() currentUserId;
  final Future<int> Function(String statusId) loadViewCount;
  final Future<List<Profile>> Function(String statusId) loadViewers;
  final Future<Map<String, List<StatusReaction>>> Function(String statusId)
      loadReactions;

  static String? _defaultCurrentUserId() => Supa.currentUser?.id;

  @override
  State<StatusInsightsScreen> createState() => _StatusInsightsScreenState();
}

class _StatusInsightsScreenState extends State<StatusInsightsScreen> {
  bool _loading = true;
  String? _error;
  int _viewCount = 0;
  List<Profile> _viewers = [];
  Map<String, List<StatusReaction>> _reactions = {};
  bool _isOwner = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final me = widget.currentUserId();
      if (me == null) {
        throw StateError('Not signed in');
      }

      final ownerId = widget.ownerUserId;
      if (ownerId == null || ownerId != me) {
        if (!mounted) return;
        setState(() {
          _isOwner = false;
          _loading = false;
        });
        return;
      }

      final viewCount = await widget.loadViewCount(widget.statusId);
      final reactions = await widget.loadReactions(widget.statusId);
      final viewers = await widget.loadViewers(widget.statusId);

      if (!mounted) return;
      setState(() {
        _viewCount = viewCount;
        _viewers = viewers;
        _reactions = reactions;
        _isOwner = true;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorMessage(e, fallback: "Couldn't load insights.");
        _loading = false;
      });
    }
  }

  void _retry() {
    setState(() {
      _loading = true;
      _error = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    const title = 'Status Insights';
    return ResponsiveAppShell(
      title: title,
      subtitle: 'Who viewed your status and how they reacted',
      navIndex: AppNav.status,
      body: _loading
          ? const AppLoader()
          : _error != null
              ? AppErrorState(
                  title: "Insights didn't load",
                  detail: _error,
                  onRetry: _retry,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!_isOwner)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Only the status owner can see who viewed it.',
                          style: TextStyle(
                              color: app_colors.P.muted, fontSize: 14),
                        ),
                      )
                    else ...[
                      _buildViewCountCard(),
                      if (_reactions.isNotEmpty) _buildReactionsSection(),
                      if (_viewers.isNotEmpty) _buildViewersList(),
                      if (_viewers.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(
                            child: Column(
                              children: [
                                Icon(Icons.visibility_outlined,
                                    size: 48, color: app_colors.P.muted),
                                SizedBox(height: 12),
                                Text(
                                  'No views yet',
                                  style: TextStyle(
                                    color: app_colors.P.text,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  'Views will appear here when people watch your status.',
                                  style: TextStyle(
                                      color: app_colors.P.muted, fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
      actions: [
        IconButton(
          tooltip: 'Back to status',
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
        ),
      ],
    );
  }

  Widget _buildViewCountCard() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: app_colors.P.surfaceHigh,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.visibility, color: app_colors.P.primary),
                const SizedBox(width: 8),
                Text(
                  'Total views',
                  style: TextStyle(
                    color: app_colors.P.muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '$_viewCount',
              style: const TextStyle(
                color: app_colors.P.text,
                fontSize: 32,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReactionsSection() {
    final total = _reactions.values.fold(0, (sum, list) => sum + list.length);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: app_colors.P.surfaceHigh,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.emoji_events, color: app_colors.P.primary),
                const SizedBox(width: 8),
                Text(
                  'Reactions',
                  style: TextStyle(
                    color: app_colors.P.muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Text(
                  '$total total',
                  style: TextStyle(
                    color: app_colors.P.muted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in _reactions.entries)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: app_colors.P.bg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: app_colors.P.muted, width: 0.5),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(entry.key, style: const TextStyle(fontSize: 16)),
                        const SizedBox(width: 6),
                        Text(
                          '${entry.value.length}',
                          style: const TextStyle(
                            color: app_colors.P.text,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildViewersList() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Viewers',
            style: TextStyle(
              color: app_colors.P.text,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          for (final viewer in _viewers)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                leading: CircleAvatar(
                  radius: 18,
                  backgroundImage: (viewer.avatarUrl ?? '').isEmpty
                      ? null
                      : cachedImageProvider(viewer.avatarUrl!),
                  backgroundColor: app_colors.surfaceHigh,
                  child: (viewer.avatarUrl ?? '').isEmpty
                      ? Text(viewer.peerInitial,
                          style: const TextStyle(
                              color: app_colors.P.text,
                              fontWeight: FontWeight.w700,
                              fontSize: 14))
                      : null,
                ),
                title: Text(viewer.label,
                    style: const TextStyle(
                        color: app_colors.P.text,
                        fontWeight: FontWeight.w600,
                        fontSize: 14)),
                subtitle: viewer.username.isNotEmpty
                    ? Text('@${viewer.username}',
                        style: const TextStyle(
                            color: app_colors.P.muted, fontSize: 12))
                    : null,
              ),
            ),
        ],
      ),
    );
  }
}
