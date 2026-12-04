import 'package:flutter/material.dart';

import '../../theme/app_colors.dart' as app_colors;
import '../../theme/app_text.dart';
import '../services/admin_service.dart';

class ReportsTab extends StatefulWidget {
  const ReportsTab({
    super.key,
    required this.service,
  });

  final AdminService service;

  @override
  State<ReportsTab> createState() => _ReportsTabState();
}

class _ReportsTabState extends State<ReportsTab> {
  List<UserReport> _reports = [];
  int _totalCount = 0;
  int _page = 0;
  final int _pageSize = 50;
  bool _loading = true;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _loadReports();
  }

  Future<void> _loadReports() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.service.listReports(page: _page, pageSize: _pageSize);
      if (mounted) {
        setState(() {
          _reports = result.reports;
          _totalCount = result.totalCount;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to load reports');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resolveReport(UserReport report) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Resolve Report?'),
        content: Text(
          'Report by ${report.reporterEmail} against ${report.reportedEmail}\n'
          'Reason: ${report.reason}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Resolve'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final result = await widget.service.resolveReport(report.id);
      if (!mounted) return;
      if (result.success) {
        setState(() => _notice = result.message);
        _loadReports();
      } else {
        setState(() => _notice = result.message ?? 'Failed to resolve');
      }
    } catch (e) {
      if (mounted) setState(() => _notice = 'Error: $e');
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
            Text('Content Moderation', style: AppText.displayLG),
            Text(
              '$_totalCount total reports',
              style: AppText.caption.copyWith(color: app_colors.P.muted),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'Review and resolve user reports. Reports are deleted after resolution.',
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
        if (_loading && _reports.isEmpty)
          const _StatusLoading()
        else
          _buildReportsTable(),
        if (!_loading && _totalCount > _pageSize)
          _buildPagination(),
      ],
    );
  }

  Widget _buildReportsTable() {
    if (_reports.isEmpty) {
      return _Panel(
        icon: Icons.flag_outlined,
        title: 'No reports found',
        child: const Text(
          'No user reports at this time.',
          style: AppText.body,
          textAlign: TextAlign.center,
        ),
      );
    }

    return _Panel(
      icon: Icons.flag,
      title: 'User Reports (showing ${_reports.length} of $_totalCount)',
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 16,
          columns: const [
            DataColumn(label: Text('Reporter', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Reported', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Reason', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Details', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Date', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Actions', style: TextStyle(fontWeight: FontWeight.w600))),
          ],
          rows: _reports.map(_buildReportRow).toList(),
        ),
      ),
    );
  }

  DataRow _buildReportRow(UserReport report) {
    return DataRow(
      cells: [
        DataCell(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(report.reporterEmail, style: const TextStyle(fontWeight: FontWeight.w500)),
              Text(report.reporterId, style: AppText.caption.copyWith(color: app_colors.P.muted)),
            ],
          ),
        ),
        DataCell(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(report.reportedEmail, style: const TextStyle(fontWeight: FontWeight.w500)),
              Text(report.reportedId, style: AppText.caption.copyWith(color: app_colors.P.muted)),
            ],
          ),
        ),
        DataCell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFFF8D8D).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFF8D8D).withValues(alpha: 0.4)),
            ),
            child: Text(
              report.reason,
              style: const TextStyle(
                color: Color(0xFFFF8D8D),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
        DataCell(
          Tooltip(
            message: report.details ?? 'No details',
            child: Text(
              report.details ?? '—',
              style: TextStyle(fontSize: 12, color: app_colors.P.muted),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ),
        ),
        DataCell(
          Text(
            _formatDateTime(report.createdAt),
            style: const TextStyle(fontSize: 12),
          ),
        ),
        DataCell(
          IconButton(
            tooltip: 'Resolve Report',
            onPressed: () => _resolveReport(report),
            icon: const Icon(Icons.check_circle, size: 18, color: Colors.green),
          ),
        ),
      ],
    );
  }

  Widget _buildPagination() {
    final totalPages = (_totalCount / _pageSize).ceil();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            onPressed: _page == 0 ? null : () => setState(() { _page--; _loadReports(); }),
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
                  onSelected: (_) => setState(() { _page = pageNum; _loadReports(); }),
                ),
              );
            },
          ),
          IconButton(
            onPressed: _page >= totalPages - 1 ? null : () => setState(() { _page++; _loadReports(); }),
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
      title: 'Loading reports',
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: CircularProgressIndicator(),
        ),
      ),
    );
  }
}
