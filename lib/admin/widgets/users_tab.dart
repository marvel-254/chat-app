import 'package:flutter/material.dart';

import '../../theme/app_colors.dart' as app_colors;
import '../../theme/app_text.dart';
import '../services/admin_service.dart';
import 'user_dialogs.dart';

class UsersTab extends StatefulWidget {
  const UsersTab({
    super.key,
    required this.service,
  });

  final AdminService service;

  @override
  State<UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends State<UsersTab> {
  List<AdminUser> _users = [];
  int _totalCount = 0;
  int _page = 0;
  final int _pageSize = 50;
  bool _loading = true;
  String? _error;
  String? _search;
  String _statusFilter = 'all';
  String? _notice;

  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadUsers() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.service.listUsers(
        page: _page,
        pageSize: _pageSize,
        search: _search,
        status: _statusFilter == 'all' ? null : _statusFilter,
      );
      if (mounted) {
        setState(() {
          _users = result.users;
          _totalCount = result.totalCount;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to load users');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onSearchChanged(String value) {
    _search = value.isEmpty ? null : value;
    _page = 0;
    _loadUsers();
  }

  void _onStatusChanged(String? value) {
    if (value != null) {
      _statusFilter = value;
      _page = 0;
      _loadUsers();
    }
  }

  Future<void> _banUser(AdminUser user) async {
    final until = await showDialog<DateTime>(
      context: context,
      builder: (_) => BanUserDialog(user: user),
    );
    if (until == null || !mounted) return;

    final reason = await showDialog<String>(
      context: context,
      builder: (_) => BanReasonDialog(),
    );
    if (reason == null || !mounted) return;

    try {
      final result = await widget.service.banUser(
        userId: user.id,
        until: until,
        reason: reason,
      );
      if (!mounted) return;
      if (result.success) {
        setState(() => _notice = result.message);
        _loadUsers();
      } else {
        setState(() => _notice = result.message ?? 'Ban failed');
      }
    } catch (e) {
      if (mounted) setState(() => _notice = 'Error: $e');
    }
  }

  Future<void> _unbanUser(AdminUser user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Unban ${user.username ?? user.email}?'),
        content: const Text('This will remove the ban and allow the user to access the app.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Unban'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final result = await widget.service.unbanUser(user.id);
      if (!mounted) return;
      if (result.success) {
        setState(() => _notice = result.message);
        _loadUsers();
      } else {
        setState(() => _notice = result.message ?? 'Unban failed');
      }
    } catch (e) {
      if (mounted) setState(() => _notice = 'Error: $e');
    }
  }

  Future<void> _blockUser(AdminUser user) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => BlockReasonDialog(),
    );
    if (reason == null || !mounted) return;

    try {
      final result = await widget.service.blockUser(userId: user.id, reason: reason);
      if (!mounted) return;
      if (result.success) {
        setState(() => _notice = result.message);
        _loadUsers();
      } else {
        setState(() => _notice = result.message ?? 'Block failed');
      }
    } catch (e) {
      if (mounted) setState(() => _notice = 'Error: $e');
    }
  }

  Future<void> _unblockUser(AdminUser user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Unblock ${user.username ?? user.email}?'),
        content: const Text('This will remove the admin block.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Unblock'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final result = await widget.service.unblockUser(user.id);
      if (!mounted) return;
      if (result.success) {
        setState(() => _notice = result.message);
        _loadUsers();
      } else {
        setState(() => _notice = result.message ?? 'Unblock failed');
      }
    } catch (e) {
      if (mounted) setState(() => _notice = 'Error: $e');
    }
  }

  Future<void> _viewUserDetails(AdminUser user) async {
    showDialog(
      context: context,
      builder: (_) => UserDetailsDialog(user: user, service: widget.service),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('User Management', style: AppText.displayLG),
            Text(
              '$_totalCount total users',
              style: AppText.caption.copyWith(color: app_colors.P.muted),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'Manage user accounts, bans, blocks, and view detailed profiles.',
          style: AppText.body,
        ),
        const SizedBox(height: 24),
        _buildFilters(),
        const SizedBox(height: 16),
        if (_error != null) ...[
          _InlineMessage(message: _error!, success: false),
          const SizedBox(height: 16),
        ],
        if (_notice != null) ...[
          _InlineMessage(message: _notice!, success: true),
          const SizedBox(height: 16),
        ],
        if (_loading && _users.isEmpty)
          const _StatusLoading()
        else
          _buildUsersTable(),
        if (!_loading && _totalCount > _pageSize)
          _buildPagination(),
      ],
    );
  }

  Widget _buildFilters() {
    return Row(
      children: [
        Expanded(
          flex: 2,
          child: TextField(
            controller: _searchController,
            decoration: InputDecoration(
              labelText: 'Search',
              hintText: 'Email or username...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _searchController.clear();
                        _onSearchChanged('');
                      },
                    )
                  : null,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onChanged: _onSearchChanged,
          ),
        ),
        const SizedBox(width: 16),
        DropdownButtonFormField<String>(
          initialValue: _statusFilter,
          decoration: const InputDecoration(
            labelText: 'Status',
            prefixIcon: Icon(Icons.filter_list),
          ),
          items: const [
            DropdownMenuItem(value: 'all', child: Text('All')),
            DropdownMenuItem(value: 'active', child: Text('Active')),
            DropdownMenuItem(value: 'banned', child: Text('Banned')),
            DropdownMenuItem(value: 'blocked', child: Text('Blocked')),
          ],
          onChanged: _onStatusChanged,
        ),
      ],
    );
  }

  Widget _buildUsersTable() {
    if (_users.isEmpty) {
      return _Panel(
        icon: Icons.people_outline,
        title: 'No users found',
        child: const Text(
          'No users match your search criteria.',
          style: AppText.body,
          textAlign: TextAlign.center,
        ),
      );
    }

    return _Panel(
      icon: Icons.people,
      title: 'Users (showing ${_users.length} of $_totalCount)',
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 16,
          columns: const [
            DataColumn(label: Text('User', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Joined', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Last Active', style: TextStyle(fontWeight: FontWeight.w600))),
            DataColumn(label: Text('Reports', style: TextStyle(fontWeight: FontWeight.w600)), numeric: true),
            DataColumn(label: Text('Actions', style: TextStyle(fontWeight: FontWeight.w600))),
          ],
          rows: _users.map(_buildUserRow).toList(),
        ),
      ),
    );
  }

  DataRow _buildUserRow(AdminUser user) {
    final statusText = user.isBanned
        ? 'Banned'
        : user.isBlocked
            ? 'Blocked'
            : user.isSuperAdmin
                ? 'Super Admin'
                : 'Active';
    final statusColor = user.isBanned
        ? const Color(0xFFFF8D8D)
        : user.isBlocked
            ? const Color(0xFFFFC857)
            : user.isSuperAdmin
                ? const Color(0xFF8B5CF6)
                : app_colors.P.success;

    return DataRow(
      cells: [
        DataCell(
          InkWell(
            onTap: () => _viewUserDetails(user),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: app_colors.P.primary.withValues(alpha: 0.2),
                  backgroundImage: user.avatarUrl != null ? NetworkImage(user.avatarUrl!) : null,
                  child: user.avatarUrl == null
                      ? Text(
                          (user.username ?? user.email).isNotEmpty
                              ? (user.username ?? user.email)[0].toUpperCase()
                              : '?',
                          style: const TextStyle(
                            color: app_colors.P.primary,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        )
                      : null,
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      user.username ?? user.email,
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                    if (user.displayName != null && user.displayName!.isNotEmpty)
                      Text(
                        user.displayName!,
                        style: AppText.caption.copyWith(color: app_colors.P.muted),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        DataCell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: statusColor.withValues(alpha: 0.4)),
            ),
            child: Text(
              statusText,
              style: TextStyle(
                color: statusColor,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        DataCell(
          Text(
            _formatDate(user.createdAt),
            style: const TextStyle(fontSize: 12),
          ),
        ),
        DataCell(
          Text(
            user.lastSeenAt != null ? _formatDate(user.lastSeenAt!) : 'Never',
            style: TextStyle(fontSize: 12, color: app_colors.P.muted),
          ),
        ),
        DataCell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: user.reportCount > 0
                  ? const Color(0xFFFF8D8D).withValues(alpha: 0.12)
                  : app_colors.P.success.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: user.reportCount > 0
                    ? const Color(0xFFFF8D8D).withValues(alpha: 0.4)
                    : app_colors.P.success.withValues(alpha: 0.4),
              ),
            ),
            child: Text(
              '${user.reportCount}',
              style: TextStyle(
                color: user.reportCount > 0 ? const Color(0xFFFF8D8D) : app_colors.P.success,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!user.isSuperAdmin) ...[
                if (!user.isBanned)
                  IconButton(
                    tooltip: 'Ban User',
                    onPressed: () => _banUser(user),
                    icon: const Icon(Icons.block, size: 18, color: Colors.red),
                  )
                else
                  IconButton(
                    tooltip: 'Unban User',
                    onPressed: () => _unbanUser(user),
                    icon: const Icon(Icons.lock_open, size: 18, color: Colors.green),
                  ),
                if (!user.isBlocked)
                  IconButton(
                    tooltip: 'Block User',
                    onPressed: () => _blockUser(user),
                    icon: const Icon(Icons.person_off, size: 18, color: Colors.orange),
                  )
                else
                  IconButton(
                    tooltip: 'Unblock User',
                    onPressed: () => _unblockUser(user),
                    icon: const Icon(Icons.person_add, size: 18, color: Colors.green),
                  ),
              ],
              IconButton(
                tooltip: 'View Details',
                onPressed: () => _viewUserDetails(user),
                icon: const Icon(Icons.visibility, size: 18),
              ),
            ],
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
            onPressed: _page == 0 ? null : () => setState(() { _page--; _loadUsers(); }),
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
                  onSelected: (_) => setState(() { _page = pageNum; _loadUsers(); }),
                ),
              );
            },
          ),
          IconButton(
            onPressed: _page >= totalPages - 1 ? null : () => setState(() { _page++; _loadUsers(); }),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime dt) {
    return '${dt.day}/${dt.month}/${dt.year}';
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
      title: 'Loading users',
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: CircularProgressIndicator(),
        ),
      ),
    );
  }
}
