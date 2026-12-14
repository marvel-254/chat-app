import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../theme/app_colors.dart' as app_colors;
import '../../services/core/supabase.dart';
import '../../services/push/push_notifications.dart';
import '../../services/security/app_lock.dart';
import '../../ui/errors.dart';
import '../auth/widgets/reauth_dialog.dart';
import '../../widgets/responsive_app_shell.dart';
import '../../ui/states.dart';

class _P {
  static const muted = app_colors.muted;
}

Future<bool> confirmPermanentAccountDeletion(BuildContext context) async {
  final firstConfirmation = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(
        Icons.warning_amber_rounded,
        color: Colors.redAccent,
        size: 36,
      ),
      title: const Text('Permanently delete your account?'),
      content: const Text(
        'Your BRO profile, messages, media, settings, and account will be permanently deleted. This cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Keep my account'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Continue'),
        ),
      ],
    ),
  );
  if (firstConfirmation != true || !context.mounted) return false;

  var confirmation = '';
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => StatefulBuilder(
          builder: (context, updateDialog) => AlertDialog(
              title: const Text('Confirm permanent deletion'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Type DELETE to permanently remove your account.'),
                  const SizedBox(height: 12),
                  TextField(
                    autofocus: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      labelText: 'Type DELETE',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (value) =>
                        updateDialog(() => confirmation = value),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                  ),
                  onPressed: confirmation.trim() == 'DELETE'
                      ? () => Navigator.pop(context, true)
                      : null,
                  child: const Text('Delete permanently'),
                ),
              ],
            ),
          ),
        ) ??
        false;
}

class AccountSettingsScreen extends StatefulWidget {
  const AccountSettingsScreen({super.key});

  @override
  State<AccountSettingsScreen> createState() => _AccountSettingsScreenState();
}

class _AccountSettingsScreenState extends State<AccountSettingsScreen> {
  bool _loading = true;
  bool _deletingAccount = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    try {
      await Supa.getProfile(Supa.currentUser!.id);
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = "We couldn't load your account settings right now.";
          _loading = false;
        });
      }
    }
  }

  Future<void> _deleteAccount() async {
    if (_deletingAccount || !mounted) return;
    final confirmed = await confirmPermanentAccountDeletion(context);
    if (!confirmed || !mounted) return;

    final reauthed = await showReauthDialog(
      context,
      title: 'Confirm your identity',
      subtitle: 'Re-authenticate before permanently deleting your account.',
    );
    if (!reauthed || !mounted) return;

    setState(() => _deletingAccount = true);
    try {
      await Supa.deleteCurrentAccount();
      // The account is already deleted remotely; clear this install's push and
      // cryptographic state before returning to the sign-in screen.
      try {
        await PushNotifications.unregisterCurrentToken();
      } catch (_) {}
      try {
        await AppLock.clearLocalData();
      } catch (_) {}
      await Supa.signOutLocally();
      if (mounted) context.go('/login');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Account deletion could not be completed. Check your connection and try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _deletingAccount = false);
    }
  }

  @override
  Widget build(BuildContext context) => ResponsiveAppShell(
        title: 'Account',
        navIndex: 0, // Settings is no longer a primary nav destination
        showBottomNavigation: false,
        leading: IconButton(
            icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
        body: _loading
            ? const FormSkeleton(label: 'Loading account')
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      if (_error != null)
                        Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: SoftErrorBanner(message: _error!)),
                      const SizedBox(height: 28),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.redAccent.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.redAccent.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.warning_amber_rounded,
                                    color: Colors.redAccent, size: 20),
                                SizedBox(width: 8),
                                Text(
                                  'Danger Zone',
                                  style: TextStyle(
                                    color: Colors.redAccent,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Permanently delete your BRO account and associated data from this device or the web.',
                              style: TextStyle(color: _P.muted, fontSize: 12),
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed:
                                  _deletingAccount ? null : _deleteAccount,
                              icon: _deletingAccount
                                  ? const SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.redAccent,
                                      ),
                                    )
                                  : const Icon(Icons.delete_forever_outlined),
                              label: Text(_deletingAccount
                                  ? 'Deleting account…'
                                  : 'Delete account permanently'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.redAccent,
                                side: const BorderSide(color: Colors.redAccent),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      );
}
