import 'package:flutter/material.dart';

import '../../theme/app_colors.dart' as app_colors;
import '../../theme/app_text.dart';
import '../services/admin_service.dart';
import 'provider_dialogs.dart';

class ProvidersTab extends StatefulWidget {
  const ProvidersTab({
    super.key,
    required this.service,
  });

  final AdminService service;

  @override
  State<ProvidersTab> createState() => _ProvidersTabState();
}

class _ProvidersTabState extends State<ProvidersTab> {
  List<AiProvider> _providers = [];
  List<AiProviderDailyUsage> _recentUsage = [];
  bool _loading = true;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.service.listProviders();
      if (mounted) {
        setState(() {
          _providers = result.providers;
          _recentUsage = result.recentUsage;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Failed to load provider data');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showCreateDialog() {
    showDialog(
      context: context,
      builder: (_) => CreateProviderDialog(
        service: widget.service,
        onSuccess: () {
          _loadData();
          setState(() => _notice = 'Provider created successfully');
        },
      ),
    );
  }

  void _showEditDialog(AiProvider provider) {
    showDialog(
      context: context,
      builder: (_) => EditProviderDialog(
        provider: provider,
        service: widget.service,
        onSuccess: () {
          _loadData();
          setState(() => _notice = 'Provider updated successfully');
        },
      ),
    );
  }

  Future<void> _deleteProvider(AiProvider provider) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "${provider.name}"?'),
        content: const Text(
          'This will permanently delete the provider configuration and its usage history. This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final result = await widget.service.deleteProvider(provider.id);
      if (!mounted) return;
      if (result.success) {
        setState(() => _notice = 'Provider deleted.');
        await _loadData();
      } else {
        setState(() => _notice = result.message ?? 'Deletion failed.');
      }
    } catch (e) {
      if (mounted) setState(() => _notice = 'Error: $e');
    }
  }

  Future<void> _resetQuota(AiProvider provider) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Reset quota for "${provider.name}"?'),
        content: const Text(
          'This will set the monthly quota used counter to zero immediately.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final result = await widget.service.resetQuota(provider.id);
      if (!mounted) return;
      if (result.success) {
        setState(() => _notice = 'Quota reset successfully.');
        await _loadData();
      } else {
        setState(() => _notice = result.message ?? 'Quota reset failed.');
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
            Text('AI Provider Management', style: AppText.displayLG),
            FilledButton.icon(
              onPressed: _showCreateDialog,
              icon: const Icon(Icons.add),
              label: const Text('Add Provider'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'Manage AI providers for Bestie chat. Providers are used in priority order (lower = higher priority). First enabled provider with a valid API key is used for chat.',
          style: AppText.body,
        ),
        if (_notice != null) ...[
          const SizedBox(height: 16),
          _InlineMessage(message: _notice!, success: true),
        ],
        if (_error != null && _providers.isEmpty) ...[
          const SizedBox(height: 16),
          _InlineMessage(message: _error!, success: false),
        ],
        const SizedBox(height: 28),
        if (_loading && _providers.isEmpty)
          const _StatusLoading()
        else ...[
          _buildProvidersTable(),
          const SizedBox(height: 20),
          _buildUsageChart(),
        ],
        const SizedBox(height: 32),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: app_colors.P.surfaceLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: app_colors.P.border),
          ),
          child: Row(
            children: [
              Icon(Icons.lock_outline, color: app_colors.P.muted, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'API keys are stored encrypted in Supabase Vault and never returned to this console.',
                  style: AppText.caption.copyWith(color: app_colors.P.muted),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildProvidersTable() {
    if (_providers.isEmpty) {
      return _Panel(
        icon: Icons.cloud_off,
        title: 'No providers configured',
        child: Column(
          children: [
            const Text(
              'Add your first AI provider to enable Bestie chat.',
              style: AppText.body,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _showCreateDialog,
              icon: const Icon(Icons.add),
              label: const Text('Add Provider'),
            ),
          ],
        ),
      );
    }

    return _Panel(
      icon: Icons.list_alt,
      title: 'Configured Providers (${_providers.length})',
      subtitle: 'Ordered by priority (lower = higher priority). First enabled provider with a valid key is used for chat.',
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 16,
          columns: const [
            DataColumn(label: Text('Provider', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Name', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Model', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Endpoint', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Quota', style: TextStyle(fontWeight: FontWeight.w600)), numeric: true),
            DataColumn(label: Text('Priority', style: TextStyle(fontWeight: FontWeight.w600)), numeric: true),
            DataColumn(label: Text('Key', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Actions', style: TextStyle(fontWeight: FontWeight.w600))),
          ],
          rows: _providers.map((p) => _buildProviderRow(p)).toList(),
        ),
      ),
    );
  }

  DataRow _buildProviderRow(AiProvider p) {
    return DataRow(
      cells: [
        DataCell(_ProviderTypeChip(type: p.provider)),
        DataCell(Text(p.name, style: const TextStyle(fontWeight: FontWeight.w500))),
        DataCell(Text(p.modelName)),
        DataCell(Text(p.endpointUrl, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis)),
        DataCell(_StatusPill(enabled: p.enabled)),
        DataCell(Text('${p.quotaUsed}/${p.quotaLimit} (${p.quotaRemaining} left)', style: const TextStyle(fontSize: 12))),
        DataCell(Text(p.priority.toString())),
        DataCell(p.hasKey ? _KeyBadge(hasKey: true) : _KeyBadge(hasKey: false)),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Edit',
                onPressed: () => _showEditDialog(p),
                icon: const Icon(Icons.edit, size: 18),
              ),
              IconButton(
                tooltip: 'Reset Quota',
                onPressed: () => _resetQuota(p),
                icon: const Icon(Icons.refresh, size: 18),
              ),
              IconButton(
                tooltip: 'Delete',
                onPressed: () => _deleteProvider(p),
                icon: const Icon(Icons.delete, size: 18, color: Colors.red),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildUsageChart() {
    if (_recentUsage.isEmpty) return const SizedBox.shrink();

    // Group by provider
    final usageByProvider = <String, List<AiProviderDailyUsage>>{};
    for (final u in _recentUsage) {
      usageByProvider.putIfAbsent(u.providerId, () => []).add(u);
    }

    // Sort by date
    for (final list in usageByProvider.values) {
      list.sort((a, b) => a.usageDay.compareTo(b.usageDay));
    }

    final usageWidgets = <Widget>[];
    for (final entry in usageByProvider.entries) {
      final provider = _providers.firstWhere(
        (p) => p.id == entry.key,
        orElse: () => AiProvider(
          id: entry.key,
          provider: 'unknown',
          name: 'Unknown',
          endpointUrl: '',
          modelName: '',
          enabled: false,
          quotaLimit: 0,
          quotaUsed: 0,
          quotaRemaining: 0,
          priority: 0,
          config: {},
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          hasKey: false,
        ),
      );
      usageWidgets.add(_buildProviderUsageChart(provider, entry.value));
      usageWidgets.add(const SizedBox(height: 16));
    }

    return _Panel(
      icon: Icons.insights_outlined,
      title: 'Usage (Last 30 Days)',
      subtitle: 'Daily request counts per provider.',
      child: Column(children: usageWidgets),
    );
  }

  Widget _buildProviderUsageChart(AiProvider provider, List<AiProviderDailyUsage> usage) {
    final maxRequests = usage.map((u) => u.requestCount).reduce((a, b) => a > b ? a : b);
    if (maxRequests == 0) {
      return Text('No recent activity for ${provider.name}', style: AppText.caption);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(provider.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
        const SizedBox(height: 12),
        SizedBox(
          height: 100,
          child: CustomPaint(
            painter: _UsageChartPainter(
              usage: usage,
              maxValue: maxRequests,
              color: _providerColor(provider.provider),
            ),
          ),
        ),
      ],
    );
  }

  Color _providerColor(String type) {
    switch (type) {
      case 'dahl': return const Color(0xFF8B5CF6);
      case 'openai': return const Color(0xFF10A37F);
      case 'anthropic': return const Color(0xFFF59E0B);
      case 'custom': return const Color(0xFF3B82F6);
      default: return app_colors.P.primary;
    }
  }
}

class _ProviderTypeChip extends StatelessWidget {
  const _ProviderTypeChip({required this.type});

  final String type;

  @override
  Widget build(BuildContext context) {
    final color = switch (type) {
      'dahl' => const Color(0xFF8B5CF6),
      'openai' => const Color(0xFF10A37F),
      'anthropic' => const Color(0xFFF59E0B),
      'custom' => const Color(0xFF3B82F6),
      _ => app_colors.P.primary,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        type.toUpperCase(),
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.enabled});

  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: (enabled ? app_colors.P.success : const Color(0xFFFFC857)).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: (enabled ? app_colors.P.success : const Color(0xFFFFC857)).withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: enabled ? app_colors.P.success : const Color(0xFFFFC857),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            enabled ? 'Enabled' : 'Disabled',
            style: TextStyle(
              color: enabled ? app_colors.P.success : const Color(0xFFFFC857),
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _KeyBadge extends StatelessWidget {
  const _KeyBadge({required this.hasKey});

  final bool hasKey;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: (hasKey ? app_colors.P.success : app_colors.P.muted).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: (hasKey ? app_colors.P.success : app_colors.P.muted).withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            hasKey ? Icons.key : Icons.key_off,
            size: 12,
            color: hasKey ? app_colors.P.success : app_colors.P.muted,
          ),
          const SizedBox(width: 4),
          Text(
            hasKey ? 'Configured' : 'Missing',
            style: TextStyle(
              color: hasKey ? app_colors.P.success : app_colors.P.muted,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.icon,
    required this.title,
    required this.child,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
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
          if (subtitle != null) ...[
            const SizedBox(height: 8),
            Text(subtitle!, style: AppText.caption),
          ],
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
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Text(message, style: TextStyle(color: color)),
      ),
    );
  }
}

class _StatusLoading extends StatelessWidget {
  const _StatusLoading();

  @override
  Widget build(BuildContext context) {
    return const _Panel(
      icon: Icons.sync,
      title: 'Loading providers',
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: CircularProgressIndicator(),
        ),
      ),
    );
  }
}

class _UsageChartPainter extends CustomPainter {
  _UsageChartPainter({
    required this.usage,
    required this.maxValue,
    required this.color,
  });

  final List<AiProviderDailyUsage> usage;
  final int maxValue;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (usage.isEmpty) return;

    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final fillPaint = Paint()
      ..color = color.withValues(alpha: 0.1)
      ..style = PaintingStyle.fill;

    final path = Path();
    final fillPath = Path();

    final width = size.width;
    final height = size.height;
    final padding = 10.0;

    final points = <Offset>[];
    for (int i = 0; i < usage.length; i++) {
      final x = padding + (width - 2 * padding) * (i / (usage.length - 1).clamp(1, double.infinity));
      final y = height - padding - (height - 2 * padding) * (usage[i].requestCount / maxValue);
      points.add(Offset(x, y));
    }

    if (points.isNotEmpty) {
      path.moveTo(points.first.dx, points.first.dy);
      for (final p in points) {
        path.lineTo(p.dx, p.dy);
      }

      fillPath.addPath(path, Offset.zero);
      fillPath.lineTo(points.last.dx, height - padding);
      fillPath.lineTo(points.first.dx, height - padding);
      fillPath.close();

      canvas.drawPath(fillPath, fillPaint);
      canvas.drawPath(path, paint);

      // Draw points
      final pointPaint = Paint()..color = color..style = PaintingStyle.fill;
      for (final p in points) {
        canvas.drawCircle(p, 3, pointPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _UsageChartPainter oldDelegate) {
    return oldDelegate.usage != usage || oldDelegate.maxValue != maxValue || oldDelegate.color != color;
  }
}
