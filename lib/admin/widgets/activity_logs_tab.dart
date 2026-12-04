import 'package:flutter/material.dart';

import '../../theme/app_colors.dart' as app_colors;
import '../../theme/app_text.dart';
import '../services/admin_service.dart';

class ActivityLogsTab extends StatefulWidget {
  const ActivityLogsTab({
    super.key,
    required this.service,
  });

  final AdminService service;

  @override
  State<ActivityLogsTab> createState() => _ActivityLogsTabState();
}

class _ActivityLogsTabState extends State<ActivityLogsTab> {
  List<ActivityLog> _logs = [];
  int _totalCount = 0;
  int _page = 0;
  final int _pageSize = 50;
  bool _loading = true;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _loadLogs();
  }

  Future<void> _loadLogs() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.service.listActivityLogs(page: _page, pageSize: _pageSize);
      if (mounted) {
        setState(() {
          _logs = result.logs;
          _totalCount = result.totalCount;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to load activity logs');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Activity Logs', style: AppText.displayLG),
            Text(
              '$_totalCount total entries',
              style: AppText.caption.copyWith(color: app_colors.P.muted),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'Audit trail of admin actions. Logs are from provider_admin_audit table.',
          style: AppText.body,
        ),
        const SizedBox(height: 24),
        if (_error != null) ...[
          _InlineMessage(message: _error!, success: false),
          const SizedBox(height: 16),
        ],
        if (_notice != null) ...[
          _InlineMessage(message: _notice!, success: true),
          const SizedBox(height: 16),
        ],
        if (_loading && _logs.isEmpty)
          const _StatusLoading()
        else
          _buildLogsTable(),
        if (!_loading && _totalCount > _pageSize)
          _buildPagination(),
      ],
    );
  }

  Widget _buildLogsTable() {
    if (_logs.isEmpty) {
      return _Panel(
        icon: Icons.history,
        title: 'No activity logs found',
        child: const Text(
          'No admin actions have been logged yet.',
          style: AppText.body,
          textAlign: TextAlign.center,
        ),
      );
    }

    return _Panel(
      icon: Icons.history,
      title: 'Activity Logs (showing ${_logs.length} of $_totalCount)',
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 16,
          columns: const [
            DataColumn(label: Text('Actor', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Action', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Target', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Details', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Time', style: TextStyle(fontWeight: FontWeight.w600))),
          ],
          rows: _logs.map(_buildLogRow).toList(),
        ),
      ),
    );
  }

  DataRow _buildLogRow(ActivityLog log) {
    return DataRow(
      cells: [
        DataCell(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(log.actorEmail, style: const TextStyle(fontWeight: FontWeight.w500)),
              Text(log.actorId, style: AppText.caption.copyWith(color: app_colors.P.muted)),
            ],
          ),
        ),
        DataCell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: _getActionColor(log.action).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _getActionColor(log.action).withValues(alpha: 0.4)),
            ),
            child: Text(
              _formatAction(log.action),
              style: TextStyle(
                color: _getActionColor(log.action),
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        DataCell(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(log.targetType, style: const TextStyle(fontWeight: FontWeight.w500)),
              Text(log.targetId, style: AppText.caption.copyWith(color: app_colors.P.muted)),
            ],
          ),
        ),
        DataCell(
          Tooltip(
            message: _formatDetails(log.details),
            child: Text(
              _formatDetails(log.details),
              style: TextStyle(fontSize: 12, color: app_colors.P.muted),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ),
        ),
        DataCell(
          Text(
            _formatDateTime(log.createdAt),
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ],
    );
  }

  Color _getActionColor(String action) {
    switch (action) {
      case 'create_provider':
      case 'create':
        return const Color(0xFF10B981);
      case 'update_provider':
      case 'update':
      case 'toggle_enabled':
        return const Color(0xFF3B82F6);
      case 'delete_provider':
      case 'delete':
        return const Color(0xFFEF4444);
      case 'ban_user':
      case 'block_user':
        return const Color(0xFFF59E0B);
      case 'unban_user':
      case 'unblock_user':
        return const Color(0xFF10B981);
      case 'resolve_report':
        return const Color(0xFF8B5CF6);
      default:
        return app_colors.P.primary;
    }
  }

  String _formatAction(String action) {
    return action
        .split('_')
        .map((w) => w[0].toUpperCase() + w.substring(1))
        .join(' ');
  }

  String _formatDetails(Map<String, dynamic> details) {
    if (details.isEmpty) return '—';
    return details.entries.map((e) => '${e.key}: ${e.value}').join(', ');
  }

  Widget _buildPagination() {
    final totalPages = (_totalCount / _pageSize).ceil();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            onPressed: _page == 0 ? null : () => setState(() { _page--; _loadLogs(); }),
            icon: const Icon(Icons.chevron_left),
          ),
          ...List.generate(
            totalPages > 5 ? 5 : totalPages,
            (index) {
              int pageNum;
              if (totalPages <= 5) {
                pageNum = index;
              } else if (_page <= 1) {
                pageNum = index;
              } else if (_page >= totalPages - 2) {
                pageNum = totalPages - 5 + index;
              } else {
                pageNum = _page - 2 + index;
              }
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: FilterChip(
                  label: Text('${pageNum + 1}'),
                  selected: _page == pageNum,
                  onSelected: (_) => setState(() { _page = pageNum; _loadLogs(); }),
                ),
              );
            },
          ),
          IconButton(
            onPressed: _page >= totalPages - 1 ? null : () => setState(() { _page++; _loadLogs(); }),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }

  String _formatDateTime(DateTime dt) {
    return '${dt.day}/${dt.month}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.icon,
    required this.title,
    required this.child,
  });

  final IconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: app_colors.P.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: app_colors.P.border.withValues(alpha: 0.85)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: app_colors.P.primary, size: 21),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: app_colors.P.text,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          child,
        ],
      ),
    );
  }
}

class _InlineMessage extends StatelessWidget {
  const _InlineMessage({required this.message, required this.success});

  final String message;
  final bool success;

  @override
  Widget build(BuildContext context) {
    final color = success ? app_colors.P.success : const Color(0xFFFF8D8D);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(message, style: TextStyle(color: color)),
    );
  }
}

class _StatusLoading extends StatelessWidget {
  const _StatusLoading();

  @override
  Widget build(BuildContext context) {
    return const _Panel(
      icon: Icons.sync,
      title: 'Loading activity logs',
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: CircularProgressIndicator(),
        ),
      ),
    );
  }
}
