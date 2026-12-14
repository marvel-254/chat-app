import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../services/core/supabase.dart';
import '../theme/app_colors.dart' as app_colors;
import '../theme/app_text.dart';
import 'services/admin_service.dart';
import 'widgets/admin_sidebar.dart';
import 'widgets/health_tab.dart';
import 'widgets/providers_tab.dart';
import 'widgets/reports_tab.dart';
import 'widgets/reviews_tab.dart';
import 'widgets/users_tab.dart';
import 'widgets/activity_logs_tab.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({
    super.key,
    this.service,
    this.operatorEmail,
    this.onSignOut,
  });

  final AdminService? service;
  final String? operatorEmail;
  final VoidCallback? onSignOut;

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  late final AdminService _service;
  AdminTab _selectedTab = AdminTab.health;
  bool _loading = true;
  String? _error;
  SystemHealth? _systemHealth;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? AdminService();
    _loadHealth();
  }

  Future<void> _loadHealth() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final health = await _service.getSystemHealth();
      if (mounted) {
        setState(() => _systemHealth = health);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Failed to load system health');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signOut() async {
    if (widget.onSignOut != null) {
      widget.onSignOut!();
      return;
    }
    try {
      await Supa.signOut();
    } catch (_) {}
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: app_colors.P.bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < 1100;
            return Row(
              children: [
                if (!isCompact)
                  AdminSidebar(
                    selectedTab: _selectedTab,
                    onTabSelected: (tab) => setState(() => _selectedTab = tab),
                    operatorEmail: widget.operatorEmail,
                    onSignOut: _signOut,
                  ),
                Expanded(
                  child: Stack(
                    children: [
                      if (isCompact)
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: _buildCompactHeader(),
                        ),
                      Positioned(
                        top: isCompact ? 60 : 0,
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: _buildTabContent(),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildCompactHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: app_colors.P.surface,
        border: Border(bottom: BorderSide(color: app_colors.P.border)),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: app_colors.P.primary,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.admin_panel_settings_outlined,
              color: app_colors.P.darkOnAccent,
              size: 18,
            ),
          ),
          const SizedBox(width: 10),
          Text('BRO OPERATIONS', style: AppText.wordmark.copyWith(fontSize: 14)),
          const Spacer(),
          PopupMenuButton<AdminTab>(
            onSelected: (tab) => setState(() => _selectedTab = tab),
            itemBuilder: (context) => AdminTab.values.map((tab) => PopupMenuItem(
              value: tab,
              child: Row(
                children: [
                  Icon(tab.icon, size: 18),
                  const SizedBox(width: 8),
                  Text(tab.label),
                ],
              ),
            )).toList(),
            child: Row(
              children: [
                Text(_selectedTab.label, style: AppText.caption),
                const SizedBox(width: 4),
                const Icon(Icons.arrow_drop_down, size: 18),
              ],
            ),
          ),
          const SizedBox(width: 12),
          IconButton(
            tooltip: 'Sign out',
            onPressed: _signOut,
            icon: const Icon(Icons.logout, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _buildTabContent() {
    if (_loading && _systemHealth == null) {
      return const _StatusLoading();
    }

    if (_error != null && _systemHealth == null) {
      return _Panel(
        icon: Icons.error_outline,
        title: 'Failed to load dashboard',
        child: Column(
          children: [
            Text(_error!, style: AppText.body, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _loadHealth,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadHealth,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: _buildSelectedTab(),
          ),
        ),
      ),
    );
  }

  Widget _buildSelectedTab() {
    switch (_selectedTab) {
      case AdminTab.health:
        return HealthTab(systemHealth: _systemHealth, onRefresh: _loadHealth);
      case AdminTab.providers:
        return ProvidersTab(service: _service);
      case AdminTab.users:
        return UsersTab(service: _service);
      case AdminTab.reviews:
        return ReviewsTab(service: _service);
      case AdminTab.reports:
        return ReportsTab(service: _service);
      case AdminTab.activity:
        return ActivityLogsTab(service: _service);
    }
  }
}

enum AdminTab {
  health(Icons.monitor_heart, 'System Health'),
  providers(Icons.bolt, 'AI Providers'),
  users(Icons.people, 'Users'),
  reviews(Icons.rate_review, 'App Reviews'),
  reports(Icons.flag, 'Reports'),
  activity(Icons.history, 'Activity Logs');

  const AdminTab(this.icon, this.label);
  final IconData icon;
  final String label;
}

class _StatusLoading extends StatelessWidget {
  const _StatusLoading();

  @override
  Widget build(BuildContext context) {
    return const _Panel(
      icon: Icons.sync,
      title: 'Loading dashboard',
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: CircularProgressIndicator(),
        ),
      ),
    );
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
