import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/avatar_config.dart';
import '../../models/profile.dart';
import '../../services/app_boot_bridge.dart';
import '../../services/avatar_upload.dart';
import '../../services/profile_setup.dart';
import '../../services/supabase.dart';
import '../../ui/errors.dart';
import '../../ui/states.dart' show BroSpinner;
import '../../widgets/cached_image.dart';
import '../../widgets/digital_avatar.dart';
import 'auth_validation.dart';
import 'widgets/bro_wordmark.dart';

enum _AvatarChoice { photo, digital }

/// Required, authenticated profile setup shown after sign-up/sign-in.
///
/// The screen deliberately has no skip action. A user must confirm a valid
/// username and choose either a photo or an enabled digital avatar before the
/// router allows them into the app.
class ProfileSetupScreen extends StatefulWidget {
  const ProfileSetupScreen({
    super.key,
    this.userId,
    this.loadProfile,
    this.loadDigitalAvatar,
    this.uploadPhoto,
    this.saveDigitalAvatar,
    this.updateProfile,
    this.completeSetup,
    this.onCompleted,
  });

  /// Optional overrides keep the flow testable without a live Supa session.
  final String? userId;
  final Future<Profile?> Function(String uid)? loadProfile;
  final Future<AvatarConfig> Function(String uid)? loadDigitalAvatar;
  final Future<String> Function(Uint8List bytes)? uploadPhoto;
  final Future<void> Function(AvatarConfig config)? saveDigitalAvatar;
  final Future<void> Function({
    required String username,
    required String displayName,
  })? updateProfile;
  final Future<void> Function()? completeSetup;
  final VoidCallback? onCompleted;

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  final _username = TextEditingController();
  final _displayName = TextEditingController();

  Profile? _profile;
  AvatarConfig _digitalConfig = const AvatarConfig();
  String? _photoUrl;
  Uint8List? _photoBytes;
  _AvatarChoice? _choice;
  bool _loading = true;
  bool _pickingPhoto = false;
  bool _saving = false;
  String? _error;

  String? get _uid => widget.userId ?? currentAuthenticatedUserId();
  bool get _busy => _pickingPhoto || _saving;

  @override
  void initState() {
    super.initState();
    appBootReady();
    _load();
  }

  @override
  void dispose() {
    _username.dispose();
    _displayName.dispose();
    super.dispose();
  }

  Future<Profile?> _getProfile(String uid) => (widget.loadProfile == null
          ? Supa.getProfile(uid)
          : widget.loadProfile!(uid))
      .timeout(profileSetupRequestTimeout);

  Future<AvatarConfig> _getDigitalAvatar(String uid) =>
      (widget.loadDigitalAvatar == null
              ? Supa.getDigitalAvatarConfig(uid)
              : widget.loadDigitalAvatar!(uid))
          .timeout(profileSetupRequestTimeout);

  Future<String> _uploadPhoto(Uint8List bytes) => widget.uploadPhoto == null
      ? Supa.uploadAvatar(bytes)
      : widget.uploadPhoto!(bytes);

  Future<void> _saveDigitalAvatar(AvatarConfig config) =>
      widget.saveDigitalAvatar == null
          ? Supa.setDigitalAvatarConfig(config)
          : widget.saveDigitalAvatar!(config);

  Future<void> _updateProfile({
    required String username,
    required String displayName,
  }) =>
      widget.updateProfile == null
          ? Supa.updateProfile(username: username, displayName: displayName)
          : widget.updateProfile!(
              username: username,
              displayName: displayName,
            );

  Future<void> _completeSetup() => widget.completeSetup == null
      ? ensureProfileSetupComplete()
      : widget.completeSetup!();

  Future<void> _load() async {
    final uid = _uid;
    if (uid == null) {
      setState(() {
        _loading = false;
        _error = 'Sign in again to finish setting up your profile.';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final profile = await _getProfile(uid);
      if (profile == null) {
        throw StateError('We could not find your profile. Please try again.');
      }
      final hasPhoto = profile.avatarUrl?.trim().isNotEmpty ?? false;
      late final AvatarConfig config;
      try {
        config = await _getDigitalAvatar(uid);
      } catch (_) {
        // An established photo is enough to confirm the profile. Do not let a
        // secondary Digital Avatar lookup failure lock that user out.
        if (!hasPhoto) rethrow;
        config = profile.avatarConfig ?? const AvatarConfig();
      }
      if (!mounted || _uid != uid) return;

      setState(() {
        _profile = profile;
        _digitalConfig = config;
        _photoUrl = profile.avatarUrl?.trim();
        _username.text = profile.username;
        _displayName.text = profile.displayName ?? '';
        _choice = config.enabled
            ? _AvatarChoice.digital
            : hasPhoto
                ? _AvatarChoice.photo
                : null;
        _loading = false;
      });

      final required = profileNeedsSetup(profile, config);
      setProfileSetupStatus(uid, required);
      if (!mounted || _uid != uid) return;
      if (!required && widget.onCompleted == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) context.go('/conversations');
        });
      }
    } catch (e) {
      if (!mounted || _uid != uid) return;
      setProfileSetupStatus(uid, true);
      setState(() {
        _loading = false;
        _error = friendlyErrorMessage(
          e,
          fallback: 'We could not load your profile. Please try again.',
        );
      });
    }
  }

  void _selectChoice(_AvatarChoice choice) {
    if (_busy) return;
    setState(() {
      _choice = choice;
      _error = null;
    });
  }

  Future<void> _pickPhoto() async {
    if (_busy) return;
    final uid = _uid;
    setState(() {
      _pickingPhoto = true;
      _error = null;
    });
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1200,
      );
      if (file == null || !mounted || _uid != uid) return;
      final bytes = await file.readAsBytes();
      await validateAvatarImage(bytes);
      if (!mounted || _uid != uid) return;
      setState(() {
        _photoBytes = bytes;
        _photoUrl = null;
        _choice = _AvatarChoice.photo;
      });
    } catch (e) {
      if (!mounted || _uid != uid) return;
      setState(() {
        _error = friendlyErrorMessage(
          e,
          fallback:
              'We could not use that photo. Choose a JPEG, PNG, WebP, or GIF under 5 MB.',
        );
      });
    } finally {
      if (mounted) setState(() => _pickingPhoto = false);
    }
  }

  void _updateDigitalConfig(AvatarConfig config) {
    if (_busy) return;
    setState(() => _digitalConfig = config);
  }

  bool get _hasAvatarChoice {
    if (_choice == _AvatarChoice.photo) {
      return _photoBytes != null || (_photoUrl?.trim().isNotEmpty ?? false);
    }
    if (_choice == _AvatarChoice.digital) return true;
    return false;
  }

  bool get _canFinish =>
      !_busy &&
      validateUsername(_username.text) == null &&
      _hasAvatarChoice;

  Future<void> _finish() async {
    if (_busy) return;
    final usernameError = validateUsername(_username.text);
    if (usernameError != null || !_hasAvatarChoice) {
      setState(() {
        _error = usernameError ??
            'Choose a photo or customize a digital avatar to continue.';
      });
      return;
    }
    final uid = _uid;
    if (uid == null) {
      setState(() => _error = 'Sign in again to finish setup.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_choice == _AvatarChoice.photo) {
        if (_photoBytes != null) {
          await _uploadPhoto(_photoBytes!);
        }
        // Keep the uploaded photo and the customised Digital Avatar, but make
        // the selected photo the active profile avatar.
        if (_digitalConfig.enabled) {
          await _saveDigitalAvatar(_digitalConfig.copyWith(enabled: false));
        }
      } else if (_choice == _AvatarChoice.digital) {
        // Enabling the Digital Avatar overrides the photo without deleting it.
        await _saveDigitalAvatar(_digitalConfig.copyWith(enabled: true));
      }
      await _updateProfile(
        username: _username.text.trim(),
        displayName: _displayName.text.trim(),
      );

      await _completeSetup();
      if (!mounted || _uid != uid) return;
      if (widget.onCompleted != null) {
        widget.onCompleted!();
        return;
      }
      context.go('/conversations');
    } catch (e) {
      if (!mounted || _uid != uid) return;
      setState(() {
        _error = friendlyErrorMessage(
          e,
          fallback: 'We could not save your profile. Please try again.',
        );
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _signOut() async {
    if (_busy) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await Supa.signOut();
      resetProfileSetupStatus();
      if (mounted) context.go('/login');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorMessage(
          e,
          fallback: 'We could not sign you out. Please try again.',
        );
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        child: Scaffold(
          body: SafeArea(
            child: _loading
                ? const _LoadingSetup()
                : _profile == null
                    ? _LoadError(
                        message: _error ?? 'We could not load your profile.',
                        onRetry: _load,
                        onSignOut: _signOut,
                        signingOut: _saving,
                      )
                    : _buildForm(),
          ),
        ),
      );

  Widget _buildForm() => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const BroWordmark(),
                const SizedBox(height: 28),
                Text(
                  'Set up your profile',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Choose a username and how people will see you. You can change these later.',
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                ),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _username,
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    hintText: 'your_username',
                    border: OutlineInputBorder(),
                  ),
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => setState(() => _error = null),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _displayName,
                  decoration: const InputDecoration(
                    labelText: 'Display name (optional)',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() => _error = null),
                ),
                const SizedBox(height: 24),
                Text(
                  'Profile picture',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Upload a photo or customize a digital avatar.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Upload a photo'),
                      selected: _choice == _AvatarChoice.photo,
                      showCheckmark: false,
                      onSelected: _busy
                          ? null
                          : (selected) {
                              if (selected) _selectChoice(_AvatarChoice.photo);
                            },
                    ),
                    ChoiceChip(
                      label: const Text('Digital avatar'),
                      selected: _choice == _AvatarChoice.digital,
                      showCheckmark: false,
                      onSelected: _busy
                          ? null
                          : (selected) {
                              if (selected) _selectChoice(_AvatarChoice.digital);
                            },
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                if (_choice == _AvatarChoice.photo) _buildPhotoPicker(),
                if (_choice == _AvatarChoice.digital) _buildDigitalEditor(),
                if (_choice == null)
                  const Text(
                    'Choose a photo or digital avatar to continue.',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _canFinish ? _finish : null,
                    icon: _saving
                        ? BroSpinner(
                            size: 18,
                            color: Theme.of(context).colorScheme.onPrimary,
                          )
                        : const Icon(Icons.check_rounded),
                    label: Text(_saving ? 'Saving…' : 'Finish setup'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Center(
                  child: TextButton(
                    onPressed: _busy ? null : _signOut,
                    child: const Text('Sign out'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _buildPhotoPicker() => Column(
        children: [
          ClipOval(
            child: SizedBox(
              width: 144,
              height: 144,
              child: _photoBytes != null
                  ? Image.memory(_photoBytes!, fit: BoxFit.cover)
                  : _photoUrl != null && _photoUrl!.isNotEmpty
                      ? CachedImage(
                          url: _photoUrl!,
                          width: 144,
                          height: 144,
                          fit: BoxFit.cover,
                          errorWidget: const Icon(Icons.person_outline, size: 64),
                        )
                      : const Icon(Icons.add_a_photo_outlined, size: 64),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _busy ? null : _pickPhoto,
            icon: _pickingPhoto
                ? const BroSpinner(size: 18)
                : const Icon(Icons.photo_library_outlined),
            label: Text(
              _photoBytes != null || (_photoUrl?.isNotEmpty ?? false)
                  ? 'Choose a different photo'
                  : 'Choose a photo',
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'JPEG, PNG, WebP, or GIF · up to 5 MB',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
        ],
      );

  Widget _buildDigitalEditor() => Column(
        children: [
          DigitalAvatar(
            config: _digitalConfig.copyWith(enabled: true),
            size: 144,
            interactive: false,
          ),
          const SizedBox(height: 16),
          _ChoiceRow(
            label: 'Preset',
            values: AvatarConfig.presets,
            selected: _digitalConfig.preset,
            onChanged: (value) =>
                _updateDigitalConfig(_digitalConfig.copyWith(preset: value)),
          ),
          const SizedBox(height: 16),
          _ChoiceRow(
            label: 'Expression',
            values: AvatarConfig.expressions,
            selected: _digitalConfig.expression,
            onChanged: (value) =>
                _updateDigitalConfig(_digitalConfig.copyWith(expression: value)),
          ),
          const SizedBox(height: 16),
          _ChoiceRow(
            label: 'Accessory',
            values: AvatarConfig.accessories,
            selected: _digitalConfig.accessory,
            onChanged: (value) =>
                _updateDigitalConfig(_digitalConfig.copyWith(accessory: value)),
          ),
          const SizedBox(height: 16),
          _SwatchRow(
            label: 'Body colour',
            values: AvatarConfig.bodyColors,
            selected: _digitalConfig.bodyHex,
            onChanged: (value) =>
                _updateDigitalConfig(_digitalConfig.copyWith(bodyHex: value)),
          ),
        ],
      );
}

class _LoadingSetup extends StatelessWidget {
  const _LoadingSetup();

  @override
  Widget build(BuildContext context) => const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BroSpinner(size: 32),
            SizedBox(height: 16),
            Text('Loading your profile…'),
          ],
        ),
      );
}

class _LoadError extends StatelessWidget {
  const _LoadError({
    required this.message,
    required this.onRetry,
    required this.onSignOut,
    required this.signingOut,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onSignOut;
  final bool signingOut;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const BroWordmark(),
                const SizedBox(height: 24),
                Text(message, textAlign: TextAlign.center),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: signingOut ? null : onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Try again'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: signingOut ? null : onSignOut,
                  child: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ),
      );
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.label,
    required this.values,
    required this.selected,
    required this.onChanged,
  });

  final String label;
  final List<String> values;
  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final value in values)
                ChoiceChip(
                  label: Text(value),
                  selected: value == selected,
                  showCheckmark: false,
                  onSelected: (_) => onChanged(value),
                ),
            ],
          ),
        ],
      );
}

class _SwatchRow extends StatelessWidget {
  const _SwatchRow({
    required this.label,
    required this.values,
    required this.selected,
    required this.onChanged,
  });

  final String label;
  final List<String> values;
  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final value in values)
                GestureDetector(
                  onTap: () => onChanged(value),
                  child: Semantics(
                    button: true,
                    label: '$label $value',
                    selected: value == selected,
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: _hexColor(value),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: value == selected
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.outline,
                          width: value == selected ? 3 : 1,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      );

  static Color _hexColor(String value) {
    final parsed = int.tryParse('FF${value.substring(1)}', radix: 16);
    return parsed == null ? const Color(0xFFD4FF00) : Color(parsed);
  }
}
