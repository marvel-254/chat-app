import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/supabase.dart';
import '../theme/app_colors.dart' as app_colors;
import '../theme/app_text.dart';
import 'services/ai_admin_service.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({
    super.key,
    this.service,
    this.canRotate,
    this.operatorEmail,
    this.onSignOut,
  });

  final AiAdminService? service;
  final bool? canRotate;
  final String? operatorEmail;
  final VoidCallback? onSignOut;

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  final _keyForm = GlobalKey<FormState>();
  final _providerKey = TextEditingController();
  late final AiAdminService _service;
  AiAdminStatus? _status;
  bool _loadingStatus = true;
  bool _rotating = false;
  String? _statusError;
  String? _rotationError;
  String? _notice;

  bool get _canRotate {
    if (widget.canRotate != null) return widget.canRotate!;
    try {
      return Supa.getAuthenticatorAssuranceLevel().currentLevel ==
          AuthenticatorAssuranceLevels.aal2;
    } catch (_) {
      return false;
    }
  }

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? AiAdminService();
    _loadStatus();
  }

  @override
  void dispose() {
    _providerKey.clear();
    _providerKey.dispose();
    super.dispose();
  }

  Future<void> _loadStatus() async {
    setState(() {
      _loadingStatus = true;
      _statusError = null;
    });
    try {
      final status = await _service.loadStatus();
      if (!mounted) return;
      setState(() => _status = status);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _statusError = _status == null
            ? 'Your account may not be provisioned as an operator, or the service is unavailable.'
            : 'Could not refresh status. Showing the last successful result.';
      });
    } finally {
      if (mounted) setState(() => _loadingStatus = false);
    }
  }

  Future<void> _rotateKey() async {
    if (!_canRotate || !_keyForm.currentState!.validate()) return;
    final providerKey = _providerKey.text;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Replace the active provider key?'),
        content: const Text(
          'This changes the shared BRO AI credential. The new value will not be shown again, and the previous value will be replaced.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Replace key'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _rotating = true;
      _rotationError = null;
      _notice = null;
    });
    try {
      final result = await _service.rotateProviderKey(providerKey);
      if (!mounted) return;
      setState(() {
        _notice =
            'Key rotated successfully. Version ${result.version} is active.';
      });
      await _loadStatus();
    } catch (_) {
      if (mounted) {
        setState(() {
          _rotationError =
              'Key rotation failed. Confirm operator access and two-factor verification, then try again.';
        });
      }
    } finally {
      if (mounted) {
        _providerKey.clear();
        setState(() => _rotating = false);
      }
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
            final compact = constraints.maxWidth < 744;
            final horizontalPadding = compact ? 16.0 : 32.0;
            final contentWidth = constraints.maxWidth.isFinite
                ? (constraints.maxWidth - horizontalPadding * 2)
                    .clamp(0, 1180)
                    .toDouble()
                : 1180.0;
            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: horizontalPadding,
                vertical: compact ? 20 : 32,
              ),
              child: Center(
                child: SizedBox(
                  width: contentWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildTopBar(compact),
                      SizedBox(height: compact ? 32 : 48),
                      Text('System status', style: AppText.displayLG),
                      const SizedBox(height: 8),
                      const Text(
                        'Monitor the central AI provider credential and its rotation history.',
                        style: AppText.body,
                      ),
                      if (_statusError != null && _status != null) ...[
                        const SizedBox(height: 16),
                        _InlineMessage(message: _statusError!, success: false),
                      ],
                      const SizedBox(height: 28),
                      if (_loadingStatus && _status == null)
                        const _StatusLoading()
                      else if (_status == null)
                        _StatusUnavailable(
                          message:
                              _statusError ?? 'System status is unavailable.',
                          onRetry: _loadStatus,
                        )
                      else ...[
                        _buildOverview(_status!, compact),
                        const SizedBox(height: 20),
                        _buildMetricsPanel(_status!.metrics),
                        const SizedBox(height: 20),
                        _buildRotationPanel(),
                        const SizedBox(height: 20),
                        _buildHistoryPanel(_status!),
                      ],
                      const SizedBox(height: 32),
                      const Text(
                        'Operator actions are verified by Supabase on every request.',
                        textAlign: TextAlign.center,
                        style: AppText.caption,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildTopBar(bool compact) {
    final email = widget.operatorEmail ?? Supa.currentUser?.email ?? 'Operator';
    final brand = Row(
      mainAxisSize: MainAxisSize.min,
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
    );

    final actions = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      children: [
        Text(email, style: AppText.caption),
        IconButton.outlined(
          tooltip: 'Refresh system status',
          onPressed: _loadingStatus ? null : _loadStatus,
          icon: const Icon(Icons.refresh),
        ),
        IconButton.outlined(
          tooltip: 'Sign out',
          onPressed: _signOut,
          icon: const Icon(Icons.logout),
        ),
      ],
    );

    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          brand,
          const SizedBox(height: 16),
          Align(alignment: Alignment.centerLeft, child: actions),
        ],
      );
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [brand, actions],
    );
  }

  Widget _buildOverview(AiAdminStatus status, bool compact) {
    final credentialCard = _Panel(
      icon: Icons.key_outlined,
      title: 'Credential configuration',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StatusPill(
            label: status.configured ? 'Configured' : 'Not configured',
            color: status.configured
                ? app_colors.P.success
                : const Color(0xFFFFC857),
          ),
          const SizedBox(height: 20),
          _DetailLine(
            label: 'Active version',
            value: status.activeVersion == null
                ? '—'
                : 'Version ${status.activeVersion}',
          ),
          const SizedBox(height: 12),
          _DetailLine(
            label: 'Last rotated',
            value: _formatDate(status.rotatedAt),
          ),
        ],
      ),
    );
    final connectionCard = _Panel(
      icon: Icons.language_outlined,
      title: 'Provider connection',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(status.providerName, style: AppText.heroTitleCompact),
          const SizedBox(height: 12),
          const _StatusPill(
            label: 'Not checked',
            color: Color(0xFF9BA0AA),
          ),
          const SizedBox(height: 12),
          const Text(
            'Connectivity checks are not enabled yet; this status does not imply live provider health.',
            style: AppText.caption,
          ),
        ],
      ),
    );

    if (compact) {
      return Column(
        children: [
          credentialCard,
          const SizedBox(height: 16),
          connectionCard,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: credentialCard),
        const SizedBox(width: 20),
        Expanded(child: connectionCard),
      ],
    );
  }

  Widget _buildRotationPanel() {
    return _Panel(
      icon: Icons.vpn_key_outlined,
      title: 'Replace provider key',
      subtitle:
          'A new key is stored centrally and never returned to this console.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_notice != null) ...[
            _InlineMessage(message: _notice!, success: true),
            const SizedBox(height: 16),
          ],
          if (_rotationError != null) ...[
            _InlineMessage(message: _rotationError!, success: false),
            const SizedBox(height: 16),
          ],
          if (!_canRotate)
            const _MfaNotice()
          else
            Form(
              key: _keyForm,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    key: const Key('admin-provider-key-field'),
                    controller: _providerKey,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    maxLength: 4096,
                    decoration: const InputDecoration(
                      labelText: 'Replacement provider key',
                      helperText:
                          'Write-only. The value is not shown in status or rotation history.',
                      counterText: '',
                      prefixIcon: Icon(Icons.lock_outline),
                    ),
                    validator: (value) {
                      final key = value ?? '';
                      if (key.trim().isEmpty || key.length < 16) {
                        return 'Enter a valid provider key.';
                      }
                      if (key.length > 4096) return 'The key is too long.';
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: _rotating ? null : _rotateKey,
                      icon: _rotating
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.autorenew),
                      label: Text(
                        _rotating ? 'Rotating…' : 'Review key rotation',
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMetricsPanel(AiAdminMetrics metrics) {
    final items = <(String, int, Color)>[
      ('Requests', metrics.requests, app_colors.P.text),
      ('Successful', metrics.successes, app_colors.P.success),
      ('Errors', metrics.errors, const Color(0xFFFF8D8D)),
      ('Limit hits', metrics.limitHits, const Color(0xFFFFC857)),
    ];
    return _Panel(
      icon: Icons.insights_outlined,
      title: 'Usage, last ${metrics.periodDays} days',
      subtitle: 'Aggregate request counts only; no prompts or message content.',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 700
              ? 4
              : constraints.maxWidth >= 400
                  ? 2
                  : 1;
          final width = (constraints.maxWidth - 12 * (columns - 1)) / columns;
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final (label, value, color) in items)
                SizedBox(
                  width: width,
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: app_colors.P.surfaceLow,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: app_colors.P.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: AppText.caption),
                        const SizedBox(height: 8),
                        Text(
                          NumberFormat.compact().format(value),
                          style: TextStyle(
                            color: color,
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHistoryPanel(AiAdminStatus status) {
    return _Panel(
      icon: Icons.history,
      title: 'Rotation history',
      subtitle: 'Only version and timestamp metadata are retained.',
      child: status.rotationHistory.isEmpty
          ? const Text('No rotations recorded yet.', style: AppText.body)
          : Column(
              children: [
                for (final (index, rotation)
                    in status.rotationHistory.indexed) ...[
                  if (index > 0)
                    Divider(
                      height: 20,
                      color: app_colors.P.border.withValues(alpha: 0.65),
                    ),
                  Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: app_colors.P.surfaceHigh,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.key_outlined,
                          size: 17,
                          color: app_colors.P.muted,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Version ${rotation.version}',
                          style: const TextStyle(
                            color: app_colors.P.text,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Flexible(
                        child: Text(
                          _formatDate(rotation.rotatedAt),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: AppText.caption,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }

  static String _formatDate(DateTime? date) {
    if (date == null) return '—';
    return DateFormat('MMM d, yyyy · HH:mm').format(date.toLocal());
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

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label, style: AppText.caption)),
        const SizedBox(width: 16),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(
              color: app_colors.P.text,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: color.withValues(alpha: 0.42)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MfaNotice extends StatelessWidget {
  const _MfaNotice();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: app_colors.P.surfaceLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: app_colors.P.border),
        ),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.shield_outlined, color: app_colors.P.primary),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'Key replacement requires an AAL2 session. Set up a TOTP factor for this operator account before rotating credentials.',
                style: AppText.body,
              ),
            ),
          ],
        ),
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
      title: 'Loading system status',
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: CircularProgressIndicator(),
        ),
      ),
    );
  }
}

class _StatusUnavailable extends StatelessWidget {
  const _StatusUnavailable({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return _Panel(
      icon: Icons.lock_outline,
      title: 'Admin status unavailable',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
              liveRegion: true, child: Text(message, style: AppText.body)),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Try again'),
          ),
        ],
      ),
    );
  }
}
