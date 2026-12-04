import 'package:flutter/material.dart';

import '../../theme/app_colors.dart' as app_colors;
import '../../theme/app_text.dart';
import '../services/admin_service.dart';

class HealthTab extends StatelessWidget {
  const HealthTab({
    super.key,
    required this.systemHealth,
    required this.onRefresh,
  });

  final SystemHealth? systemHealth;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    if (systemHealth == null) {
      return const _EmptyState(message: 'Loading system health...');
    }

    final health = systemHealth!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildMetricsGrid(health),
        const SizedBox(height: 24),
        _buildProviderHealthSection(health),
        const SizedBox(height: 24),
        _buildQuickActions(),
      ],
    );
  }

  Widget _buildMetricsGrid(SystemHealth health) {
    final metrics = [
      _MetricData(
        label: 'Total Users',
        value: _formatNumber(health.totalUsers),
        icon: Icons.people_outline,
        color: const Color(0xFF3B82F6),
        trend: '+12%',
        trendPositive: true,
      ),
      _MetricData(
        label: 'Active (24h)',
        value: _formatNumber(health.activeUsers24h),
        icon: Icons.visibility_outlined,
        color: const Color(0xFF10B981),
        trend: '+5%',
        trendPositive: true,
      ),
      _MetricData(
        label: 'Active (7d)',
        value: _formatNumber(health.activeUsers7d),
        icon: Icons.calendar_today_outlined,
        color: const Color(0xFF8B5CF6),
        trend: '+8%',
        trendPositive: true,
      ),
      _MetricData(
        label: 'Active (30d)',
        value: _formatNumber(health.activeUsers30d),
        icon: Icons.trending_up_outlined,
        color: const Color(0xFFF59E0B),
        trend: '+3%',
        trendPositive: true,
      ),
      _MetricData(
        label: 'Conversations',
        value: _formatNumber(health.totalConversations),
        icon: Icons.chat_bubble_outline,
        color: const Color(0xFFEC4899),
        trend: '+22%',
        trendPositive: true,
      ),
      _MetricData(
        label: 'Messages',
        value: _formatNumber(health.totalMessages),
        icon: Icons.message_outlined,
        color: const Color(0xFF06B6D4),
        trend: '+18%',
        trendPositive: true,
      ),
      _MetricData(
        label: 'Calls',
        value: _formatNumber(health.totalCalls),
        icon: Icons.call_outlined,
        color: const Color(0xFFEF4444),
        trend: '+7%',
        trendPositive: true,
      ),
      _MetricData(
        label: 'Avg Response',
        value: '${health.avgResponseTimeMs}ms',
        icon: Icons.speed_outlined,
        color: const Color(0xFF6366F1),
        trend: '-12%',
        trendPositive: true,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth > 800;
        final crossAxisCount = isWide ? 4 : 2;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: 16,
            mainAxisSpacing: 16,
            childAspectRatio: isWide ? 1.4 : 1.2,
          ),
          itemCount: metrics.length,
          itemBuilder: (context, index) => _MetricCard(data: metrics[index]),
        );
      },
    );
  }

  Widget _buildProviderHealthSection(SystemHealth health) {
    if (health.providerHealth.isEmpty) {
      return _Panel(
        icon: Icons.bolt,
        title: 'AI Provider Health',
        subtitle: 'No providers configured',
        child: const Text(
          'Add AI providers to enable Bestie chat functionality.',
          style: AppText.body,
        ),
      );
    }

    return _Panel(
      icon: Icons.bolt,
      title: 'AI Provider Health',
      subtitle: '${health.providerHealth.where((p) => p.isHealthy).length} of ${health.providerHealth.length} healthy',
      child: Column(
        children: health.providerHealth.map((p) => _ProviderHealthRow(provider: p)).toList(),
      ),
    );
  }

  Widget _buildQuickActions() {
    return _Panel(
      icon: Icons.flash_on,
      title: 'Quick Actions',
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          _ActionButton(
            icon: Icons.refresh,
            label: 'Refresh Health',
            onPressed: onRefresh,
          ),
          _ActionButton(
            icon: Icons.bolt,
            label: 'Manage Providers',
            onPressed: () {
              // Navigate to providers tab - handled by parent
            },
          ),
          _ActionButton(
            icon: Icons.people,
            label: 'View All Users',
            onPressed: () {},
          ),
          _ActionButton(
            icon: Icons.flag,
            label: 'Check Reports',
            onPressed: () {},
          ),
        ],
      ),
    );
  }

  String _formatNumber(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
    return n.toString();
  }
}

class _MetricData {
  const _MetricData({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.trend,
    required this.trendPositive,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final String trend;
  final bool trendPositive;
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.data});

  final _MetricData data;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: app_colors.P.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: app_colors.P.border.withValues(alpha: 0.85)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: data.color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(data.icon, color: data.color, size: 20),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: (data.trendPositive ? app_colors.P.success : const Color(0xFFFF8D8D))
                      .withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  data.trend,
                  style: TextStyle(
                    color: data.trendPositive ? app_colors.P.success : const Color(0xFFFF8D8D),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            data.value,
            style: const TextStyle(
              color: app_colors.P.text,
              fontSize: 28,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            data.label,
            style: AppText.caption.copyWith(color: app_colors.P.muted),
          ),
        ],
      ),
    );
  }
}

class _ProviderHealthRow extends StatelessWidget {
  const _ProviderHealthRow({required this.provider});

  final ProviderHealth provider;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: provider.isHealthy ? app_colors.P.success : const Color(0xFFFF8D8D),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  provider.providerName,
                  style: const TextStyle(
                    color: app_colors.P.text,
                    fontWeight: FontWeight.w500,
                    fontSize: 14,
                  ),
                ),
                Text(
                  'Last checked: ${_formatTime(provider.lastCheck)} • ${provider.latencyMs}ms latency',
                  style: AppText.caption.copyWith(color: app_colors.P.muted),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: (provider.isHealthy ? app_colors.P.success : const Color(0xFFFF8D8D))
                  .withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: (provider.isHealthy ? app_colors.P.success : const Color(0xFFFF8D8D))
                    .withValues(alpha: 0.4),
              ),
            ),
            child: Text(
              provider.isHealthy ? 'Healthy' : 'Issues',
              style: TextStyle(
                color: provider.isHealthy ? app_colors.P.success : const Color(0xFFFF8D8D),
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        foregroundColor: app_colors.P.text,
        side: BorderSide(color: app_colors.P.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(message, style: AppText.body, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
