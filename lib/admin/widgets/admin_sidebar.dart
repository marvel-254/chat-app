import 'package:flutter/material.dart';

import '../../services/core/supabase.dart';
import '../../theme/app_colors.dart' as app_colors;
import '../../theme/app_text.dart';
import '../admin_dashboard_screen.dart';

class AdminSidebar extends StatelessWidget {
  const AdminSidebar({
    super.key,
    required this.selectedTab,
    required this.onTabSelected,
    required this.operatorEmail,
    required this.onSignOut,
  });

  final AdminTab selectedTab;
  final ValueChanged<AdminTab> onTabSelected;
  final String? operatorEmail;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 260,
      decoration: BoxDecoration(
        color: app_colors.P.surface,
        border: Border(
          right: BorderSide(color: app_colors.P.border.withValues(alpha: 0.85)),
        ),
      ),
      child: Column(
        children: [
          _buildHeader(),
          const SizedBox(height: 24),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: AdminTab.values.map((tab) => _buildNavItem(tab)).toList(),
            ),
          ),
          _buildFooter(),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    final email = operatorEmail ?? Supa.currentUser?.email ?? 'Operator';
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: app_colors.P.primary,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(
                  Icons.admin_panel_settings_outlined,
                  color: app_colors.P.darkOnAccent,
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('BRO', style: AppText.wordmark),
                  const SizedBox(height: 3),
                  Text(
                    'OPERATIONS',
                    style: AppText.eyebrow.copyWith(color: app_colors.P.primary),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: app_colors.P.surfaceLow,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: app_colors.P.border),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: app_colors.P.primary,
                  child: Text(
                    email.isNotEmpty ? email[0].toUpperCase() : 'O',
                    style: const TextStyle(
                      color: app_colors.P.darkOnAccent,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        email,
                        style: AppText.caption.copyWith(fontWeight: FontWeight.w500),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        'Operator',
                        style: AppText.caption.copyWith(color: app_colors.P.muted, fontSize: 10),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavItem(AdminTab tab) {
    final isSelected = selectedTab == tab;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => onTabSelected(tab),
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: isSelected ? app_colors.P.primary.withValues(alpha: 0.15) : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isSelected ? app_colors.P.primary.withValues(alpha: 0.4) : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  tab.icon,
                  size: 20,
                  color: isSelected ? app_colors.P.primary : app_colors.P.muted,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    tab.label,
                    style: TextStyle(
                      color: isSelected ? app_colors.P.text : app_colors.P.muted,
                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                      fontSize: 14,
                    ),
                  ),
                ),
                if (isSelected)
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: app_colors.P.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFooter() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          const Divider(color: app_colors.P.border),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onSignOut,
            icon: const Icon(Icons.logout, size: 18),
            label: const Text('Sign Out'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 44),
              foregroundColor: app_colors.P.muted,
              side: BorderSide(color: app_colors.P.border),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'BRO Operations Console v1.0',
            style: AppText.caption.copyWith(fontSize: 11, color: app_colors.P.muted),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
