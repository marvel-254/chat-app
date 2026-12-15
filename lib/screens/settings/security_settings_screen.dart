import 'package:flutter/material.dart';
import 'dart:async' show unawaited;
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Presence;

import '../../services/supabase.dart';
import '../../services/app_lock.dart';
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
  Duration? _autoLockTimer;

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
      final profile = await Supa.getProfile(Supa.currentUser!.id);
      if (!mounted) return;
      _autoLockTimer = profile?.autoLockTimer;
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
                      Text('App Lock',
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 10),
                      ValueListenableBuilder<bool>(
                        valueListenable: AppLock.enabled,
                        builder: (context, enabled, _) {
                          return SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('App Lock'),
                            subtitle: Text(
                              'Require biometrics or a PIN when you come back',
                              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
                            ),
                            value: enabled,
                            onChanged: (v) async {
                              if (v && !await AppLock.hasPin()) {
                                if (!context.mounted) return;
                                final set = await promptSetPin(context);
                                if (!set) return;
                              }
                              await AppLock.setEnabled(v);
                              if (v) {
                                final timeout = await AppLock.timeoutSeconds();
                                final seconds = _autoLockTimer?.inSeconds ??
                                    (timeout == 15 ? 60 : timeout);
                                await AppLock.setTimeoutSeconds(
                                    seconds == 0 ? 60 : seconds);
                              }
                            },
                          );
                        },
                      ),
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
                                const Expanded(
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
                              ? const BroSpinner(size: 20, color: Theme.of(context).colorScheme.onPrimary)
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
        style: const TextStyle(color: Theme.of(context).colorScheme.onSurface),
        decoration: InputDecoration(
          labelText: widget.label,
          labelStyle: const TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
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
              borderSide: const BorderSide(color: Theme.of(context).colorScheme.primary, width: 1.5)),
        ),
      );
}