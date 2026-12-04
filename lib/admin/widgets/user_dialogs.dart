import 'package:flutter/material.dart';

import '../../theme/app_colors.dart' as app_colors;
import '../../theme/app_text.dart';
import '../services/admin_service.dart';

class BanUserDialog extends StatefulWidget {
  const BanUserDialog({super.key, required this.user});

  final AdminUser user;

  @override
  State<BanUserDialog> createState() => BanUserDialogState();
}

class BanUserDialogState extends State<BanUserDialog> {
  DateTime _selectedDate = DateTime.now().add(const Duration(days: 7));
  TimeOfDay _selectedTime = TimeOfDay.now();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Ban ${widget.user.username ?? widget.user.email}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Select ban duration:'),
          const SizedBox(height: 16),
          ListTile(
            leading: const Icon(Icons.calendar_today),
            title: const Text('Date'),
            subtitle: Text(
              '${_selectedDate.day}/${_selectedDate.month}/${_selectedDate.year}',
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
            onTap: () async {
              final date = await showDatePicker(
                context: context,
                initialDate: _selectedDate,
                firstDate: DateTime.now(),
                lastDate: DateTime.now().add(const Duration(days: 365)),
              );
              if (date != null && mounted) setState(() => _selectedDate = date);
            },
          ),
          ListTile(
            leading: const Icon(Icons.access_time),
            title: const Text('Time'),
            subtitle: Text(
              _selectedTime.format(context),
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
            onTap: () async {
              final time = await showTimePicker(
                context: context,
                initialTime: _selectedTime,
              );
              if (time != null && mounted) setState(() => _selectedTime = time);
            },
          ),
          const SizedBox(height: 8),
          Text(
            'User will be banned until: ${_selectedDate.day}/${_selectedDate.month}/${_selectedDate.year} ${_selectedTime.format(context)}',
            style: AppText.caption.copyWith(color: app_colors.P.muted),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final until = DateTime(
              _selectedDate.year,
              _selectedDate.month,
              _selectedDate.day,
              _selectedTime.hour,
              _selectedTime.minute,
            );
            Navigator.of(context).pop(until);
          },
          style: FilledButton.styleFrom(backgroundColor: Colors.red),
          child: const Text('Ban User'),
        ),
      ],
    );
  }
}

class BanReasonDialog extends StatefulWidget {
  const BanReasonDialog({super.key});

  @override
  State<BanReasonDialog> createState() => BanReasonDialogState();
}

class BanReasonDialogState extends State<BanReasonDialog> {
  final _controller = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Ban Reason'),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _controller,
          decoration: const InputDecoration(
            labelText: 'Reason',
            hintText: 'Enter reason for ban...',
            prefixIcon: Icon(Icons.report),
          ),
          maxLines: 3,
          validator: (v) => v?.trim().isEmpty ?? true ? 'Required' : null,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              Navigator.of(context).pop(_controller.text.trim());
            }
          },
          child: const Text('Confirm'),
        ),
      ],
    );
  }
}

class BlockReasonDialog extends StatefulWidget {
  const BlockReasonDialog({super.key});

  @override
  State<BlockReasonDialog> createState() => BlockReasonDialogState();
}

class BlockReasonDialogState extends State<BlockReasonDialog> {
  final _controller = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Block Reason'),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _controller,
          decoration: const InputDecoration(
            labelText: 'Reason',
            hintText: 'Enter reason for admin block...',
            prefixIcon: Icon(Icons.person_off),
          ),
          maxLines: 3,
          validator: (v) => v?.trim().isEmpty ?? true ? 'Required' : null,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              Navigator.of(context).pop(_controller.text.trim());
            }
          },
          style: FilledButton.styleFrom(backgroundColor: Colors.orange),
          child: const Text('Confirm'),
        ),
      ],
    );
  }
}

class UserDetailsDialog extends StatefulWidget {
  const UserDetailsDialog({
    super.key,
    required this.user,
    required this.service,
  });

  final AdminUser user;
  final AdminService service;

  @override
  State<UserDetailsDialog> createState() => _UserDetailsDialogState();
}

class _UserDetailsDialogState extends State<UserDetailsDialog> {
  AdminUser? _detailedUser;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadDetails();
  }

  Future<void> _loadDetails() async {
    final user = await widget.service.getUserDetails(widget.user.id);
    if (mounted) {
      setState(() {
        _detailedUser = user;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.user.username ?? widget.user.email),
      content: SizedBox(
        width: 500,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_detailedUser != null) ...[
                      _buildDetailRow('Email', widget.user.email),
                      _buildDetailRow('Username', widget.user.username ?? 'Not set'),
                      _buildDetailRow('Display Name', widget.user.displayName ?? 'Not set'),
                      _buildDetailRow('User ID', widget.user.id),
                      _buildDetailRow('Created', _formatDateTime(widget.user.createdAt)),
                      _buildDetailRow('Last Sign In', widget.user.lastSignInAt != null
                          ? _formatDateTime(widget.user.lastSignInAt!)
                          : 'Never'),
                      _buildDetailRow('Last Seen', widget.user.lastSeenAt != null
                          ? _formatDateTime(widget.user.lastSeenAt!)
                          : 'Never'),
                      _buildDetailRow('Email Verified', widget.user.emailConfirmedAt != null
                          ? _formatDateTime(widget.user.emailConfirmedAt!)
                          : 'No'),
                      _buildDetailRow('Status', widget.user.isBanned
                          ? 'Banned until ${_formatDateTime(widget.user.bannedUntil!)}'
                          : widget.user.isBlocked
                              ? 'Blocked'
                              : 'Active'),
                      _buildDetailRow('Reports', '${widget.user.reportCount}'),
                      if (widget.user.bannedUntil != null && !widget.user.isBanned)
                        _buildDetailRow('Previous Ban', 'Expired on ${_formatDateTime(widget.user.bannedUntil!)}'),
                    ],
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: AppText.caption.copyWith(color: app_colors.P.muted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDateTime(DateTime dt) {
    return '${dt.day}/${dt.month}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }
}
