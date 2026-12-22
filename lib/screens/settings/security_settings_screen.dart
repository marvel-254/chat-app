import 'package:flutter/material.dart';
import 'dart:async' show unawaited;
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Presence;

import '../../services/supabase.dart';
import '../../services/app_lock.dart';
import '../../services/app_lock_controller.dart';

import '../../ui/errors.dart';
import '../../services/hibp_password_check.dart';
import '../auth/widgets/reauth_dialog.dart';
import '../auth/widgets/password_strength_meter.dart';
import '../auth/auth_validation.dart';
import '../lock_gate.dart';
import 'widgets/totp_enrollment_dialog.dart';
import '../../widgets/responsive_app_shell.dart';
import '../../ui/states.dart';

class SecuritySettingsScreen extends StatefulWidget {
  const SecuritySettingsScreen({super.key});

  @override
  State<SecuritySettingsScreen> createState() => _SecuritySettingsScreenState();
}

class _SecuritySettingsScreenState extends State<SecuritySettingsScreen> {
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  bool _mfaBusy = false;
  bool _signingOutOthers = false;
  Factor? _totpFactor;
  String? _error;

  @override
  void initState() {
    super.initState();
    _password.addListener(() {
      if (mounted) setState(() {});
    });
    _loadProfile();
  }

  Future<void> _loadMfaState() async {
    try {
      final factors = await Supa.listMfaFactors();
      if (mounted) {
        setState(() => _totpFactor = factors.totp.firstOrNull);
      }
    } catch (_) {}
  }

  Future<void> _enable2fa() async {
    if (_mfaBusy) return;
    setState(() => _mfaBusy = true);
    try {
      final enabled = await showTotpEnrollmentDialog(context);
      if (enabled && mounted) {
        await _loadMfaState();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Two-factor authentication enabled.')),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _mfaBusy = false);
    }
  }

  Future<void> _disable2fa() async {
    final factor = _totpFactor;
    if (_mfaBusy || factor == null) return;
    final reauthed = await showReauthDialog(
      context,
      title: 'Disable Two-Factor Auth',
      subtitle: 'Confirm your identity before turning off 2FA.',
    );
    if (!reauthed || !mounted) return;
    setState(() => _mfaBusy = true);
    try {
      await Supa.unenrollMfaFactor(factor.id);
      if (mounted) {
        setState(() => _totpFactor = null);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Two-factor authentication disabled.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e))),
        );
      }
    } finally {
      if (mounted) setState(() => _mfaBusy = false);
    }
  }

  Future<void> _signOutOtherDevices() async {
    if (_signingOutOthers) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out other devices?'),
        content: const Text(
          'Every other active BRO session will be signed out. This device will stay signed in.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign out others'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _signingOutOthers = true);
    try {
      await Supa.signOutOtherSessions();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('All other devices signed out.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e))),
        );
      }
    } finally {
      if (mounted) setState(() => _signingOutOthers = false);
    }
  }

  Future<void> _loadProfile() async {
    try {
      await Supa.getProfile(Supa.currentUser!.id);
      if (!mounted) return;
      setState(() => _loading = false);
      _profileLoaded = true;
      unawaited(_loadMfaState());
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = "We couldn't load your security settings right now.";
          _loading = false;
        });
      }
    }
  }

  bool _profileLoaded = false;

  Future<void> _save() async {
    if (_password.text.isNotEmpty) {
      final passwordError = validatePassword(_password.text);
      if (passwordError != null) {
        setState(() => _error = passwordError);
        return;
      }
    }
    if (_password.text != _confirmPassword.text) {
      setState(() => _error = "Those passwords don't match yet.");
      return;
    }
    if (_password.text.isNotEmpty) {
      final leaked = await HibpPasswordCheck.isLeaked(_password.text);
      if (!mounted) return;
      if (leaked) {
        setState(() => _error =
            'This password has appeared in a known data breach. Please choose a different one.');
        return;
      }
      final reauthed = await showReauthDialog(
        context,
        title: 'Confirm password change',
        subtitle: 'Verify your identity before updating your password.',
      );
      if (!reauthed || !mounted) return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_password.text.isNotEmpty) {
        await Supa.client.auth
            .updateUser(UserAttributes(password: _password.text));
      }
      _password.clear();
      _confirmPassword.clear();
      await _loadProfile();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Security settings saved.')));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = friendlyErrorMessage(e,
            fallback: "We couldn't save those changes."));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _password.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ResponsiveAppShell(
        title: 'Security',
        navIndex: 0, // Settings is no longer a primary nav destination
        showBottomNavigation: false,
        leading:
            IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
        body: _loading
            ? const FormSkeleton(label: 'Loading security')
            : !_profileLoaded
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.error_outline,
                              size: 48,
                              color: Theme.of(context).colorScheme.error),
                          const SizedBox(height: 16),
                          Text(
                            _error != null
                                ? 'Failed to load security'
                                : 'Unable to load security',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium,
                            textAlign: TextAlign.center,
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              _error!,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(color: Theme.of(context).colorScheme.error),
                              textAlign: TextAlign.center,
                            ),
                          ],
                          const SizedBox(height: 24),
                          FilledButton.icon(
                            onPressed: _loadProfile,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    ))
                : Center(
                    child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: ListView(padding: const EdgeInsets.all(24), children: [
                      const SizedBox(height: 20),
                      const _AppLockSection(),
                      const SizedBox(height: 24),
                      const SizedBox(height: 24),
                      Text('Security',
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface,
                          borderRadius: BorderRadius.circular(14),
                          border:
                              Border.all(color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.5)),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Icon(
                                  _totpFactor != null
                                      ? Icons.verified_user_outlined
                                      : Icons.shield_outlined,
                                  color: _totpFactor != null
                                      ? Theme.of(context).colorScheme.tertiary
                                      : Theme.of(context).colorScheme.onSurfaceVariant,
                                  size: 20,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('Two-Factor Authentication',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w600)),
                                      Text(
                                        _totpFactor != null
                                            ? 'Enabled (Authenticator app)'
                                            : 'Off · Add an extra layer of security',
                                        style: TextStyle(
                                            color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: _mfaBusy
                                      ? null
                                      : (_totpFactor != null
                                          ? _disable2fa
                                          : _enable2fa),
                                  child: Text(
                                    _totpFactor != null ? 'Disable' : 'Enable',
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 20),
                            Row(
                              children: [
                                Icon(Icons.devices_other_outlined,
                                    color: Theme.of(context).colorScheme.onSurfaceVariant, size: 20),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('Other active sessions',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w600)),
                                      Text(
                                        'Sign out all other devices immediately',
                                        style: TextStyle(
                                            color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: _signingOutOthers
                                      ? null
                                      : _signOutOtherDevices,
                                  child: Text(_signingOutOthers
                                      ? 'Signing out…'
                                      : 'Sign out others'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.devices_outlined),
                        title: const Text('Linked devices'),
                        subtitle: const Text(
                            'Review active devices and sign out other sessions'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push('/settings/linked-devices'),
                      ),
                      const SizedBox(height: 24),
                      Text('Change password',
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 10),
                      _SettingsField(
                          controller: _password,
                          label: 'New password',
                          icon: Icons.lock_outline,
                          obscure: true),
                      PasswordStrengthMeter(password: _password.text),
                      const SizedBox(height: 14),
                      _SettingsField(
                          controller: _confirmPassword,
                          label: 'Confirm new password',
                          icon: Icons.lock_outline,
                          obscure: true),
                      if (_error != null)
                        Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: SoftErrorBanner(message: _error!)),
                      const SizedBox(height: 22),
                      FilledButton(
                          onPressed: _saving ? null : _save,
                          style: FilledButton.styleFrom(
                            backgroundColor: Theme.of(context).colorScheme.primary,
                            foregroundColor: Theme.of(context).colorScheme.onPrimary,
                            minimumSize: const Size.fromHeight(50),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                            textStyle: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w700),
                          ),
                          child: _saving
                              ? BroSpinner(size: 20, color: Theme.of(context).colorScheme.onPrimary)
                              : const Text('Save changes')),
                    ]),
                  )),
      );
}

class _SettingsField extends StatefulWidget {
  const _SettingsField({
    required this.controller,
    required this.label,
    required this.icon,
    this.obscure = false,
  });
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool obscure;

  @override
  State<_SettingsField> createState() => _SettingsFieldState();
}

class _SettingsFieldState extends State<_SettingsField> {
  late bool _obscured = widget.obscure;

  @override
  Widget build(BuildContext context) => TextField(
        controller: widget.controller,
        obscureText: _obscured,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
        decoration: InputDecoration(
          labelText: widget.label,
          labelStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          prefixIcon: Icon(widget.icon, color: Theme.of(context).colorScheme.onSurfaceVariant),
          suffixIcon: widget.obscure
              ? IconButton(
                  icon: Icon(
                    _obscured
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  tooltip: _obscured ? 'Show password' : 'Hide password',
                  onPressed: () => setState(() => _obscured = !_obscured),
                )
              : null,
          filled: true,
          fillColor: Theme.of(context).colorScheme.surface,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: Theme.of(context).colorScheme.primary, width: 1.5)),
        ),
      );
}

/// Comprehensive App Lock section for Settings → Security.
/// Provides:
///   • Security overview (enabled, biometric, last unlock, lockout)
///   • Enable/disable with PIN setup gate
///   • Change PIN (requires current PIN confirmation)
///   • Biometric unlock toggle (independent of PIN)
///   • Auto-lock interval selector (including "Immediately")
///   • Lock Now manual action
///   • Privacy toggles: notification previews, screen switcher protection
///   • Recovery guidance and web/desktop caveats
///   • Secure confirm before destructive actions
class _AppLockSection extends StatefulWidget {
  const _AppLockSection();

  @override
  State<_AppLockSection> createState() => _AppLockSectionState();
}

class _AppLockSectionState extends State<_AppLockSection> {
  bool _busy = false;
  String? _error;
  Duration? _lockoutRemaining;
  DateTime? _lastUnlocked;

  @override
  void initState() {
    super.initState();
    _refreshOverview();
  }

  Future<void> _refreshOverview() async {
    final lockout = await AppLock.lockoutRemaining();
    final last = await AppLock.lastUnlockedAt();
    if (!mounted) return;
    setState(() {
      _lockoutRemaining = lockout;
      if (last != null) {
        _lastUnlocked = DateTime.fromMillisecondsSinceEpoch(last);
      }
    });
  }

  Future<void> _setError(String? msg) async {
    if (!mounted) return;
    setState(() => _error = msg);
    if (msg != null) {
      await Future.delayed(const Duration(seconds: 5));
      if (mounted) setState(() => _error = null);
    }
  }

  // ────────────────────────────────────────────────────────────────
  // 1) Enable / Disable with secure confirmation
  // ────────────────────────────────────────────────────────────────

  Future<void> _toggleEnabled(bool targetEnabled) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (targetEnabled) {
        // Require PIN setup before enabling
        final hasPin = await AppLock.hasPin();
        if (!hasPin) {
          if (!mounted) return;
          final set = await promptSetPin(context);
          if (!set) return;
        }
      } else {
        // Disable requires current PIN/biometric confirmation
        if (!mounted) return;
        final confirmed = await _confirmCurrentIdentity(
          context,
          reason: 'Turn off App Lock',
        );
        if (!confirmed) return;
      }
      await AppLock.setEnabled(targetEnabled);
      if (targetEnabled) {
        await AppLockController.instance.setEnabled(true);
      } else {
        await AppLockController.instance.setEnabled(false);
      }
      await _refreshOverview();
      if (!mounted) return;
      setState(() => _busy = false);
    } catch (e) {
      await _setError(e.toString());
      setState(() => _busy = false);
    }
  }

  // ────────────────────────────────────────────────────────────────
  // 2) Change PIN — requires current PIN verification
  // ────────────────────────────────────────────────────────────────

  Future<void> _changePin() async {
    if (_busy) return;
    final confirmed = await _confirmCurrentIdentity(
      context,
      reason: 'Change your PIN',
    );
    if (!confirmed) return;

    if (!mounted) return;
    final newPinSet = await promptSetPin(context);
    if (newPinSet) {
      await _refreshOverview();
    }
  }

  // ────────────────────────────────────────────────────────────────
  // 3) Biometric toggle (independent of PIN)
  // ────────────────────────────────────────────────────────────────

  Future<void> _toggleBiometrics(bool targetEnabled) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (targetEnabled) {
        // Verify availability first
        final available = await AppLock.isBiometricAvailable();
        if (!available) {
          if (!mounted) return;
          await _showAvailabilityDialog();
          setState(() => _busy = false);
          return;
        }
      }
      await AppLock.setBiometricEnabledLocally(targetEnabled);
      await _refreshOverview();
      setState(() => _busy = false);
    } catch (e) {
      await _setError(e.toString());
      setState(() => _busy = false);
    }
  }

  // ────────────────────────────────────────────────────────────────
  // 4) Auto-lock selector
  // ────────────────────────────────────────────────────────────────

  Future<void> _setAutoLock(AppLockAutoLock option) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await AppLock.setAutoLock(option);
      await AppLockController.instance.setAutoLockSeconds(option.seconds);
      await _refreshOverview();
      setState(() => _busy = false);
    } catch (e) {
      await _setError(e.toString());
      setState(() => _busy = false);
    }
  }

  // ────────────────────────────────────────────────────────────────
  // 5) Lock Now
  // ────────────────────────────────────────────────────────────────

  void _lockNow() {
    AppLockController.instance.lockNow();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('App locked')),
    );
  }

  // ────────────────────────────────────────────────────────────────
  // 6) Privacy toggles
  // ────────────────────────────────────────────────────────────────

  Future<void> _toggleHideNotifications(bool value) async {
    await AppLock.setHideNotificationPreviews(value);
    await _refreshOverview();
  }

  Future<void> _toggleSwitcherProtection(bool value) async {
    await AppLock.setSwitcherProtection(value);
    await _refreshOverview();
  }

  // ────────────────────────────────────────────────────────────────
  // Helpers
  // ────────────────────────────────────────────────────────────────

  Future<bool> _confirmCurrentIdentity(
    BuildContext context, {
    required String reason,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: SizedBox(
          width: 380,
          height: 480,
          child: LockGate(
            title: 'Confirm your identity',
            reason: reason,
            onUnlocked: () => Navigator.of(context).pop(true),
            allowSkip: false,
          ),
        ),
      ),
    );
    return result == true;
  }

  Future<void> _showAvailabilityDialog() async {
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Biometrics not available'),
        content: const Text(
          'This device does not have biometric hardware enrolled, '
          'or the OS does not support it. '
          'You can still use your PIN.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  String _formatLockout(Duration? d) {
    if (d == null) return '';
    final minutes = d.inMinutes;
    final seconds = d.inSeconds % 60;
    if (minutes > 0) {
      return '${minutes}m ${seconds}s remaining';
    }
    return '${seconds}s remaining';
  }

  String _formatLastUnlocked(DateTime? dt) {
    if (dt == null) return 'Never unlocked this session';
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  // ────────────────────────────────────────────────────────────────
  // Build
  // ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return ValueListenableBuilder<bool>(
      valueListenable: AppLock.enabled,
      builder: (context, enabled, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Text('App Lock',
                style: TextStyle(
                    color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),

            // Security overview card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: cs.outline.withValues(alpha: 0.5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        enabled ? Icons.lock_outline : Icons.lock_open_outlined,
                        color: enabled
                            ? cs.primary
                            : cs.onSurfaceVariant,
                        size: 20,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              enabled ? 'App Lock is ON' : 'App Lock is OFF',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            Text(
                              enabled
                                  ? 'Biometrics and PIN protect this app'
                                  : 'No local lock; anyone can open the app',
                              style: TextStyle(
                                  color: cs.onSurfaceVariant, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: enabled,
                        onChanged: _busy ? null : _toggleEnabled,
                      ),
                    ],
                  ),

                  // Sub-status row: biometric, lockout, last unlock
                  if (enabled) ...[
                    const SizedBox(height: 10),
                    const Divider(height: 1),
                    const SizedBox(height: 10),
                    ValueListenableBuilder<bool>(
                      valueListenable: AppLock.biometricEnabled,
                      builder: (context, bioEnabled, _) => _StatusRow(
                        icon: bioEnabled
                            ? Icons.fingerprint
                            : Icons.fingerprint_outlined,
                        label: 'Biometric unlock',
                        value: bioEnabled ? 'Enabled' : 'Disabled',
                        valueColor: bioEnabled ? cs.primary : cs.onSurfaceVariant,
                        trailing: Switch(
                          value: bioEnabled,
                          onChanged: _busy ? null : _toggleBiometrics,
                        ),
                      ),
                    ),
                    if (_lockoutRemaining != null) ...[
                      const SizedBox(height: 8),
                      _StatusRow(
                        icon: Icons.timer_outlined,
                        label: 'Lockout',
                        value: _formatLockout(_lockoutRemaining),
                        valueColor: cs.error,
                      ),
                    ],
                    const SizedBox(height: 8),
                    _StatusRow(
                      icon: Icons.history_outlined,
                      label: 'Last unlocked',
                      value: _formatLastUnlocked(_lastUnlocked),
                      valueColor: cs.onSurfaceVariant,
                    ),
                  ],
                ],
              ),
            ),

            if (!enabled) ...[
              const SizedBox(height: 16),
              Text(
                'Turn on App Lock to protect BRO with a PIN and/or biometrics.',
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
              ),
            ] else ...[
              const SizedBox(height: 16),

              // ───── PIN management ─────
              Text('PIN',
                  style: TextStyle(
                      color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(14),
                  border:
                      Border.all(color: cs.outline.withValues(alpha: 0.5)),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.pin_outlined, size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Change PIN',
                                  style: TextStyle(fontWeight: FontWeight.w600)),
                              Text(
                                '4–6 digits. Requires current PIN.',
                                style: TextStyle(
                                    color: cs.onSurfaceVariant, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: _busy ? null : _changePin,
                          child: const Text('Change'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              // ───── Auto-lock selector ─────
              Text('Auto-lock',
                  style: TextStyle(
                      color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              ValueListenableBuilder<AppLockAutoLock>(
                valueListenable: AppLock.autoLock,
                builder: (context, currentAutoLock, _) {
                  return Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cs.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: cs.outline.withValues(alpha: 0.5)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Lock after leaving the app',
                            style: TextStyle(
                                color: cs.onSurfaceVariant, fontSize: 13)),
                        const SizedBox(height: 8),
                        RadioGroup<AppLockAutoLock>(
                          groupValue: currentAutoLock,
                          onChanged: (v) {
                            if (_busy || v == null) return;
                            _setAutoLock(v);
                          },
                          child: Column(
                            children: [
                              ...AppLockAutoLock.values.map((opt) => RadioListTile<AppLockAutoLock>(
                                    contentPadding: EdgeInsets.zero,
                                    dense: true,
                                    title: Text(opt.label),
                                    value: opt,
                                  )),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),

              const SizedBox(height: 12),

              // ───── Lock Now ─────
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: cs.outline.withValues(alpha: 0.5)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.lock_outlined, size: 20),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Lock now',
                              style: TextStyle(fontWeight: FontWeight.w600)),
                          Text(
                            'Immediately lock the app; requires PIN/biometric to return.',
                            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _lockNow,
                      child: const Text('Lock now'),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              // ───── Privacy toggles ─────
              Text('Privacy',
                  style: TextStyle(
                      color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: cs.outline.withValues(alpha: 0.5)),
                ),
                child: Column(
                  children: [
                    _PrivacyToggle(
                      icon: Icons.notifications_outlined,
                      title: 'Hide notification previews',
                      subtitle:
                          'Shows only "New message" when app is locked',
                      storageKey: 'hideNotifs',
                      getter: AppLock.hideNotificationPreviews,
                      setter: _toggleHideNotifications,
                    ),
                    const Divider(height: 1),
                    _PrivacyToggle(
                      icon: Icons.apps_outlined,
                      title: 'Screen switcher protection',
                      subtitle:
                          'Hides app content in recent apps / app switcher (Android FLAG_SECURE)',
                      storageKey: 'switcher',
                      getter: AppLock.switcherProtection,
                      setter: _toggleSwitcherProtection,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // ───── Recovery / caveats ─────
              _RecoveryCard(),
              const SizedBox(height: 12),
              _WebCaveatCard(),
            ],

            // Error banner
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cs.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, color: cs.error, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(_error!,
                          style: TextStyle(color: cs.error, fontSize: 13)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(() => _error = null),
                    ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Reusable status row for the overview card.
class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, color: cs.onSurfaceVariant, size: 18),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: TextStyle(
                      color: cs.onSurfaceVariant, fontSize: 12)),
              Text(value,
                  style: TextStyle(
                      color: valueColor ?? cs.onSurface,
                      fontSize: 13,
                      fontWeight: FontWeight.w500)),
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// Privacy toggle row with async getter/setter.
class _PrivacyToggle extends StatefulWidget {
  const _PrivacyToggle({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.storageKey,
    required this.getter,
    required this.setter,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String storageKey;
  final Future<bool> Function() getter;
  final Future<void> Function(bool) setter;

  @override
  State<_PrivacyToggle> createState() => _PrivacyToggleState();
}

class _PrivacyToggleState extends State<_PrivacyToggle> {
  bool _value = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    widget.getter().then((v) {
      if (!mounted) return;
      setState(() {
        _value = v;
        _loading = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Opacity(
      opacity: _loading ? 0.6 : 1,
      child: Row(
        children: [
          Icon(widget.icon, color: cs.onSurfaceVariant, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.title,
                    style: const TextStyle(fontWeight: FontWeight.w500)),
                Text(widget.subtitle,
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
              ],
            ),
          ),
          Switch(
            value: _value,
            onChanged: _loading
                ? null
                : (v) async {
                    await widget.setter(v);
                    if (mounted) setState(() => _value = v);
                  },
          ),
        ],
      ),
    );
  }
}

/// Recovery guidance card: explains what happens if you forget your PIN.
class _RecoveryCard extends StatelessWidget {
  const _RecoveryCard();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.primaryContainer.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.primary.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.help_outline, color: cs.primary, size: 20),
              const SizedBox(width: 8),
              Text('If you forget your PIN',
                  style: TextStyle(
                      color: cs.primary,
                      fontWeight: FontWeight.w600,
                      fontSize: 14)),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'There is no backdoor. If you forget your PIN, you must:\n'
            '• Use biometrics (if enabled) to unlock, then change the PIN.\n'
            '• Or uninstall and reinstall the app — this erases local data\n'
            '  (your messages and contacts are in the cloud and will sync).\n\n'
            'We do not store your PIN or any recovery key on our servers. '
            'This is intentional: only you can unlock the app.',
            style: TextStyle(color: cs.onSurface, fontSize: 12, height: 1.4),
          ),
        ],
      ),
    );
  }
}

/// Web / desktop caveat: browser-based builds cannot match native security.
class _WebCaveatCard extends StatelessWidget {
  const _WebCaveatCard();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outline.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: cs.onSurfaceVariant, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Web and desktop versions cannot fully enforce App Lock.\n'
              '• DevTools, browser storage, and session restore can bypass.\n'
              '• Screenshot/recording prevention is not possible.\n'
              '• Screen switcher protection is not available.\n'
              '• Lock is enforced in-app only; a determined user with local\n'
              '  access can view cached data.\n\n'
              'For true local privacy, use the native Android or iOS app.',
              style: TextStyle(
                  color: cs.onSurfaceVariant, fontSize: 11, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}
