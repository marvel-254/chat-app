import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../theme/app_colors.dart' as app_colors;
import '../../services/core/supabase.dart';
import '../../models/profile.dart';
import '../../ui/errors.dart';
import '../../widgets/responsive_app_shell.dart';
import '../../ui/states.dart';

class _P {
  static const muted = app_colors.muted;
  static const primary = app_colors.volt;
  static const darkOnAccent = app_colors.darkOnVolt;
}

class PrivacySettingsScreen extends StatefulWidget {
  const PrivacySettingsScreen({super.key, this.loadProfile});

  final Future<Profile?> Function()? loadProfile;

  @override
  State<PrivacySettingsScreen> createState() => _PrivacySettingsScreenState();
}

class _PrivacySettingsScreenState extends State<PrivacySettingsScreen> {
  bool _loading = true;
  bool _profileLoaded = false;
  String? _error;
  String _photoVisibility = 'everyone';
  String _statusVisibility = 'everyone';
  String _aboutVisibility = 'everyone';
  bool _readReceiptsEnabled = true;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    if (!_loading && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final profile = widget.loadProfile == null
          ? await Supa.getProfile(Supa.currentUser!.id)
          : await widget.loadProfile!.call();
      if (!mounted) return;
      _photoVisibility = profile?.photoVisibility ?? 'everyone';
      _statusVisibility = profile?.statusVisibility ?? 'everyone';
      _aboutVisibility = profile?.aboutVisibility ?? 'everyone';
      _readReceiptsEnabled = profile?.readReceiptsEnabled ?? true;
      _profileLoaded = true;
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _profileLoaded = false;
          _error = "We couldn't load your privacy settings right now.";
          _loading = false;
        });
      }
    }
  }

  Future<void> _save() async {
    if (_loading || !_profileLoaded || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await Supa.updateProfileDetails(
        photoVisibility: _photoVisibility,
        statusVisibility: _statusVisibility,
        aboutVisibility: _aboutVisibility,
        readReceiptsEnabled: _readReceiptsEnabled,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Privacy settings saved.')));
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

  bool _saving = false;

  @override
  Widget build(BuildContext context) => ResponsiveAppShell(
        title: 'Privacy & Safety',
        navIndex: 0, // Settings is no longer a primary nav destination
        showBottomNavigation: false,
        leading: IconButton(
            icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
        body: _loading
            ? const FormSkeleton(label: 'Loading privacy')
            : !_profileLoaded
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.error_outline, size: 48),
                          const SizedBox(height: 12),
                          const Text(
                            'Could not load your privacy settings',
                            textAlign: TextAlign.center,
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 8),
                            Text(_error!, textAlign: TextAlign.center),
                          ],
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: _loadProfile,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                : Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: ListView(
                        padding: const EdgeInsets.all(24),
                        children: [
                          Text('Profile visibility',
                              style: TextStyle(
                                  color: _P.muted,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 10),
                          DropdownButtonFormField<String>(
                            initialValue: _photoVisibility,
                            decoration: const InputDecoration(
                                labelText: 'Profile photo visible to',
                                helperText:
                                    'Applies in BRO. Direct image links are public.',
                                helperMaxLines: 2),
                            items: const [
                              DropdownMenuItem(
                                  value: 'everyone', child: Text('Everyone')),
                              DropdownMenuItem(
                                  value: 'contacts',
                                  child: Text('My contacts')),
                              DropdownMenuItem(
                                  value: 'nobody', child: Text('Nobody')),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => _photoVisibility = v);
                              }
                            },
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            initialValue: _statusVisibility,
                            decoration: const InputDecoration(
                                labelText: 'Online status visible to'),
                            items: const [
                              DropdownMenuItem(
                                  value: 'everyone', child: Text('Everyone')),
                              DropdownMenuItem(
                                  value: 'contacts',
                                  child: Text('My contacts')),
                              DropdownMenuItem(
                                  value: 'nobody', child: Text('Nobody')),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => _statusVisibility = v);
                              }
                            },
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            initialValue: _aboutVisibility,
                            decoration: const InputDecoration(
                                labelText: 'About visible to'),
                            items: const [
                              DropdownMenuItem(
                                  value: 'everyone', child: Text('Everyone')),
                              DropdownMenuItem(
                                  value: 'contacts',
                                  child: Text('My contacts')),
                              DropdownMenuItem(
                                  value: 'nobody', child: Text('Nobody')),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => _aboutVisibility = v);
                              }
                            },
                          ),
                          const SizedBox(height: 24),
                          Text('Messages',
                              style: TextStyle(
                                  color: _P.muted,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 10),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Read receipts'),
                            subtitle: Text(
                              'Let others know when you have read their messages',
                              style: TextStyle(color: _P.muted, fontSize: 12),
                            ),
                            value: _readReceiptsEnabled,
                            onChanged: (v) =>
                                setState(() => _readReceiptsEnabled = v),
                          ),
                          const SizedBox(height: 24),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.star_outline),
                            title: const Text('Close friends'),
                            subtitle: const Text(
                                'Choose who can see statuses shared with your private list'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () =>
                                context.push('/settings/close-friends'),
                          ),
                          const SizedBox(height: 24),
                          if (_error != null)
                            Padding(
                                padding: const EdgeInsets.only(top: 16),
                                child: SoftErrorBanner(message: _error!)),
                          const SizedBox(height: 22),
                          FilledButton(
                              onPressed: _saving ? null : _save,
                              style: FilledButton.styleFrom(
                                backgroundColor: _P.primary,
                                foregroundColor: _P.darkOnAccent,
                                minimumSize: const Size.fromHeight(50),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14)),
                                textStyle: const TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.w700),
                              ),
                              child: _saving
                                  ? const BroSpinner(
                                      size: 20, color: _P.darkOnAccent)
                                  : const Text('Save changes')),
                        ],
                      ),
                    ),
                  ),
      );
}
