import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';

import '../../theme/app_colors.dart' as app_colors;
import '../../services/supabase.dart';
import '../../services/avatar_upload.dart';
import 'avatar_crop_screen.dart';
import '../../models/profile.dart';
import '../../models/profile_theme.dart';
import '../../models/game_profile.dart';
import '../../models/avatar_config.dart';
import '../../ui/states.dart';
import '../../ui/errors.dart';
import '../../widgets/digital_avatar.dart';
import '../chat/widgets/avatar.dart';
import '../../widgets/responsive_app_shell.dart';

class _P {
  static const surface = app_colors.surface;
  static const surfaceHigh = app_colors.surfaceHigh;
  static const border = app_colors.border;
  static const text = app_colors.text;
  static const muted = app_colors.muted;
  static const primary = app_colors.volt;
  static const darkOnAccent = app_colors.darkOnVolt;
}

class ProfileSettingsScreen extends StatefulWidget {
  const ProfileSettingsScreen({super.key});

  @override
  State<ProfileSettingsScreen> createState() => _ProfileSettingsScreenState();
}

class _ProfileSettingsScreenState extends State<ProfileSettingsScreen> {
  final _username = TextEditingController();
  final _displayName = TextEditingController();
  final _about = TextEditingController();
  final _profileStatus = TextEditingController();
  final _profileColor = TextEditingController(text: '#D4FF00');
  final _gameUsername = TextEditingController();
  final _gameStatus = TextEditingController();

  Profile? _profile;
  Uint8List? _avatarPreview;
  String? _avatarUrlOverride;
  bool _uploadingAvatar = false;
  String? _coverImagePath;
  String? _coverImageUrl;
  String? _profileMusicPath;
  String? _profileMusicName;
  bool _animatedAvatarEnabled = false;
  String? _animatedAvatarPath;
  AvatarConfig? _digitalAvatar;
  bool _uploadingProfileMedia = false;
  bool _loading = true;
  bool _saving = false;
  bool _profileLoaded = false;
  String? _gamePlatform;
  String _gameVisibility = 'everyone';
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    try {
      final profile = await Supa.getProfile(Supa.currentUser!.id);
      if (!mounted) return;
      _profile = profile;
      _username.text = profile?.username ?? '';
      _displayName.text = profile?.displayName ?? '';
      _about.text = profile?.about ?? '';
      _profileStatus.text = profile?.theme.statusMessage ?? '';
      _profileColor.text = profile?.theme.colorHex ?? '#D4FF00';
      _coverImagePath = profile?.theme.coverImagePath;
      _profileMusicPath = profile?.theme.musicPath;
      _profileMusicName = profile?.theme.musicName;
      _animatedAvatarEnabled = profile?.theme.animatedAvatarEnabled ?? false;
      _animatedAvatarPath = profile?.theme.animatedAvatarPath;
      _coverImageUrl = _coverImagePath == null
          ? null
          : Supa.profileMediaUrl(_coverImagePath!);
      _gamePlatform = profile?.gamePlatform;
      _gameUsername.text = profile?.gameUsername ?? '';
      _gameStatus.text = profile?.gameStatus ?? '';
      _gameVisibility = profile?.gameVisibility ?? 'everyone';
      final avatarUid = profile?.id ?? Supa.currentUser?.id;
      if (avatarUid != null) {
        try {
          _digitalAvatar = await Supa.getDigitalAvatarConfig(avatarUid);
        } catch (_) {
          _digitalAvatar = null;
        }
      }
      if (!mounted) return;
      setState(() => _loading = false);
      _profileLoaded = true;
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = "We couldn't load your profile settings right now.";
          _loading = false;
          _profileLoaded = false;
        });
      }
    }
  }

  Future<void> _pickAvatar() async {
    if (_uploadingAvatar || _saving) return;
    final owner = Supa.currentUser?.id;
    if (owner == null) return;
    setState(() => _uploadingAvatar = true);
    try {
      final file = await ImagePicker().pickImage(
          source: ImageSource.gallery, imageQuality: 95, maxWidth: 1600);
      if (file == null || !mounted || Supa.currentUser?.id != owner) return;
      final bytes = await file.readAsBytes();
      if (!mounted || Supa.currentUser?.id != owner) return;
      avatarFormat(bytes);
      if (!mounted) return;
      // Let the user crop/zoom before optimizing/uploading so what they see
      // is what gets stored.
      final crop = await Navigator.of(context).push<AvatarCropResult?>(
        MaterialPageRoute<AvatarCropResult?>(
          builder: (_) => AvatarCropScreen(bytes: bytes),
        ),
      );
      if (!mounted || Supa.currentUser?.id != owner) return;
      if (crop == null) return; // cancelled -> keep the current photo
      // Optimize (crop to the chosen square + resize + re-encode, EXIF
      // stripped) so the stored avatar is a consistent square with no EXIF/GPS.
      final Uint8List optimized =
          await optimizeAvatar(bytes, side: crop.side, center: crop.center);
      if (!mounted || Supa.currentUser?.id != owner) return;
      setState(() => _avatarPreview = optimized);
      final url = await Supa.uploadAvatar(optimized);
      if (!mounted || Supa.currentUser?.id != owner) return;
      setState(() => _avatarUrlOverride = url);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile picture updated.')),
      );
    } catch (error) {
      if (!mounted || Supa.currentUser?.id != owner) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(friendlyErrorMessage(error,
            fallback:
                "We couldn't update your photo. Try a JPEG, PNG, WebP, or GIF under 5 MB.")),
      ));
    } finally {
      if (mounted) {
        setState(() {
          _avatarPreview = null;
          _uploadingAvatar = false;
        });
      }
    }
  }

  Future<void> _pickCover() async {
    if (_uploadingProfileMedia) return;
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 2400,
        maxHeight: 1200,
      );
      if (file == null) return;
      setState(() => _uploadingProfileMedia = true);
      final path =
          await Supa.uploadProfileCover(await file.readAsBytes(), file.name);
      if (!mounted) return;
      setState(() {
        _coverImagePath = path;
        _coverImageUrl = Supa.profileMediaUrl(path);
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = friendlyErrorMessage(e,
            fallback: 'Choose a JPEG, PNG, or WebP image under 10 MB.'));
      }
    } finally {
      if (mounted) setState(() => _uploadingProfileMedia = false);
    }
  }

  Future<void> _pickProfileMusic() async {
    if (_uploadingProfileMedia) return;
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['mp3', 'm4a', 'aac', 'wav', 'ogg', 'webm'],
      );
      if (files.isEmpty) return;
      final file = files.first;
      setState(() => _uploadingProfileMedia = true);
      final path =
          await Supa.uploadProfileMusic(await file.readAsBytes(), file.name);
      if (!mounted) return;
      setState(() {
        _profileMusicPath = path;
        _profileMusicName = file.name;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = friendlyErrorMessage(e,
            fallback: 'Choose an audio file under 15 MB.'));
      }
    } finally {
      if (mounted) setState(() => _uploadingProfileMedia = false);
    }
  }

  Future<void> _pickAnimatedAvatar() async {
    if (_uploadingProfileMedia) return;
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null) return;
      setState(() => _uploadingProfileMedia = true);
      final path =
          await Supa.uploadAnimatedAvatar(await file.readAsBytes(), file.name);
      if (!mounted) return;
      setState(() {
        _animatedAvatarPath = path;
        _animatedAvatarEnabled = true;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = friendlyErrorMessage(e,
            fallback: 'Choose an animated GIF avatar under 5 MB.'));
      }
    } finally {
      if (mounted) setState(() => _uploadingProfileMedia = false);
    }
  }

  void _clearGameProfile() {
    setState(() {
      _gamePlatform = null;
      _gameUsername.clear();
      _gameStatus.clear();
    });
  }

  Color _profileColorValue() {
    final value = _profileColor.text.trim();
    if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(value)) return _P.primary;
    return Color(int.parse('FF${value.substring(1)}', radix: 16));
  }

  Future<void> _save() async {
    if (_uploadingAvatar || !_profileLoaded) return;
    final username = _username.text.trim();
    final profileColor = _profileColor.text.trim().toUpperCase();
    if (username.length < 3 ||
        !RegExp(r'^[a-zA-Z0-9_.-]+$').hasMatch(username)) {
      setState(() => _error =
          'Usernames need at least 3 letters, numbers, dots, dashes, or underscores.');
      return;
    }
    if (!RegExp(r'^#[0-9A-F]{6}$').hasMatch(profileColor)) {
      setState(() =>
          _error = 'Profile color must be a six-digit hex value like #D4FF00.');
      return;
    }
    final gameError = gameProfileError(
      platform: _gamePlatform,
      username: _gameUsername.text,
      status: _gameStatus.text,
    );
    if (gameError != null) {
      setState(() => _error = gameError);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await Supa.updateProfile(
          username: username, displayName: _displayName.text);
      await Supa.updateProfileDetails(about: _about.text);
      await Supa.updateGameProfile(
        platform: _gamePlatform,
        username: _gamePlatform == null ? null : _gameUsername.text.trim(),
        status: _gamePlatform == null || _gameStatus.text.trim().isEmpty
            ? null
            : _gameStatus.text.trim(),
        visibility: _gameVisibility,
      );
      await Supa.updateProfileTheme(ProfileTheme(
        colorHex: profileColor,
        coverImagePath: _coverImagePath,
        musicPath: _profileMusicPath,
        musicName: _profileMusicName,
        animatedAvatarEnabled: _animatedAvatarEnabled,
        animatedAvatarPath: _animatedAvatarPath,
        statusMessage: _profileStatus.text.trim().isEmpty
            ? null
            : _profileStatus.text.trim(),
      ));
      _avatarUrlOverride = null;
      await _loadProfile();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Profile saved.')));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = friendlyErrorMessage(e,
            fallback:
                "We couldn't save those changes. If you picked a new username, it might already be taken."));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _settingsAvatar() => Avatar(
        name: _profile?.peerInitial ?? '?',
        url: _avatarUrlOverride ?? _profile?.avatarUrl,
        size: 96,
      );

  @override
  void dispose() {
    _username.dispose();
    _displayName.dispose();
    _about.dispose();
    _profileStatus.dispose();
    _profileColor.dispose();
    _gameUsername.dispose();
    _gameStatus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ResponsiveAppShell(
        title: 'Profile',
        navIndex: 0, // Settings is no longer a primary nav destination
        showBottomNavigation: false,
        leading: IconButton(
            icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
        body: _loading
            ? const FormSkeleton(label: 'Loading profile')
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
                              ? 'Failed to load profile'
                              : 'Unable to load profile',
                          style: Theme.of(context).textTheme.titleMedium,
                          textAlign: TextAlign.center,
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _error!,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(
                                    color: Theme.of(context).colorScheme.error),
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
                    child: ListView(
                      padding: const EdgeInsets.all(24),
                      children: [
                        Center(
                            child: Column(children: [
                          if (_avatarPreview case final bytes?)
                            ClipOval(
                              child: Image.memory(bytes,
                                  width: 96,
                                  height: 96,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) =>
                                      _settingsAvatar()),
                            )
                          else if (_avatarUrlOverride == null &&
                              (_digitalAvatar?.enabled ?? false))
                            DigitalAvatar(config: _digitalAvatar!, size: 96)
                          else
                            _settingsAvatar(),
                          TextButton.icon(
                              onPressed: _uploadingAvatar || _saving
                                  ? null
                                  : _pickAvatar,
                              icon: _uploadingAvatar
                                  ? const BroSpinner(size: 16)
                                  : const Icon(Icons.photo_camera_outlined),
                              label: Text(_uploadingAvatar
                                  ? 'Uploading…'
                                  : 'Change profile picture')),
                        ])),
                        const SizedBox(height: 16),
                        _SettingsField(
                            controller: _displayName,
                            label: 'Display name',
                            icon: Icons.badge_outlined),
                        const SizedBox(height: 14),
                        _SettingsField(
                            controller: _username,
                            label: 'Username',
                            icon: Icons.alternate_email),
                        const SizedBox(height: 14),
                        _SettingsField(
                            controller: _about,
                            label: 'About (max 160 characters)',
                            icon: Icons.info_outline),
                        const SizedBox(height: 20),
                        Text('Gaming profile',
                            style: TextStyle(
                                color: _P.muted, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text(
                            'Show friends your game handle and what you are playing.',
                            style: TextStyle(
                                color: _P.muted.withValues(alpha: 0.7),
                                fontSize: 12)),
                        const SizedBox(height: 10),
                        DropdownButtonFormField<String?>(
                          initialValue: _gamePlatform,
                          decoration:
                              const InputDecoration(labelText: 'Platform'),
                          hint: const Text('Not set'),
                          items: [
                            const DropdownMenuItem(
                                value: null, child: Text('Not set')),
                            for (final entry in gamePlatforms)
                              DropdownMenuItem(
                                  value: entry.value, child: Text(entry.label)),
                          ],
                          onChanged: (v) => setState(() => _gamePlatform = v),
                        ),
                        const SizedBox(height: 12),
                        _SettingsField(
                            controller: _gameUsername,
                            label: 'Game username',
                            icon: Icons.sports_esports_outlined,
                            enabled: _gamePlatform != null),
                        const SizedBox(height: 12),
                        _SettingsField(
                            controller: _gameStatus,
                            label: 'Currently playing',
                            icon: Icons.videogame_asset_outlined,
                            enabled: _gamePlatform != null,
                            maxLength: gameStatusMaxLength),
                        if (_gamePlatform != null) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final game in suggestedGames)
                                ActionChip(
                                  label: Text(game),
                                  backgroundColor: _P.surfaceHigh,
                                  side: BorderSide(
                                      color: _P.border.withValues(alpha: 0.5)),
                                  labelStyle: const TextStyle(
                                      color: _P.text,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500),
                                  onPressed: () =>
                                      setState(() => _gameStatus.text = game),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          initialValue: _gameVisibility,
                          decoration: const InputDecoration(
                              labelText: 'Gaming profile visible to'),
                          items: const [
                            DropdownMenuItem(
                                value: 'everyone', child: Text('Everyone')),
                            DropdownMenuItem(
                                value: 'contacts', child: Text('My contacts')),
                            DropdownMenuItem(
                                value: 'nobody', child: Text('Nobody')),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _gameVisibility = v);
                          },
                        ),
                        if (_gamePlatform != null)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: _clearGameProfile,
                              icon: const Icon(Icons.delete_outline_outlined,
                                  size: 16),
                              label: const Text('Clear gaming profile'),
                            ),
                          ),
                        const SizedBox(height: 20),
                        Text('Profile theme',
                            style: TextStyle(
                                color: _P.muted, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _profileColor,
                          textCapitalization: TextCapitalization.characters,
                          maxLength: 7,
                          style: const TextStyle(color: _P.text),
                          decoration: InputDecoration(
                            labelText: 'Profile color',
                            hintText: '#D4FF00',
                            prefixIcon: Container(
                              margin: const EdgeInsets.all(12),
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                color: _profileColorValue(),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 4),
                        TextField(
                          controller: _profileStatus,
                          maxLength: 80,
                          style: const TextStyle(color: _P.text),
                          decoration: const InputDecoration(
                            labelText: 'Profile status message',
                            hintText: 'What are you up to?',
                            prefixIcon: Icon(Icons.short_text_outlined),
                          ),
                        ),
                        const SizedBox(height: 10),
                        InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: _uploadingProfileMedia ? null : _pickCover,
                          child: Container(
                            height: 132,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: _P.surface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: _P.border),
                              image: _coverImageUrl == null
                                  ? null
                                  : DecorationImage(
                                      image: NetworkImage(_coverImageUrl!),
                                      fit: BoxFit.cover,
                                    ),
                            ),
                            child: _coverImageUrl == null
                                ? const Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(Icons.panorama_outlined,
                                          color: _P.muted),
                                      SizedBox(height: 6),
                                      Text('Upload cover image',
                                          style: TextStyle(color: _P.text)),
                                      SizedBox(height: 3),
                                      Text('JPEG, PNG, or WebP up to 10 MB',
                                          style: TextStyle(
                                              color: _P.muted, fontSize: 12)),
                                    ],
                                  )
                                : Align(
                                    alignment: Alignment.bottomRight,
                                    child: Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: FilledButton.tonalIcon(
                                        onPressed: _pickCover,
                                        icon: const Icon(Icons.edit_outlined,
                                            size: 16),
                                        label: const Text('Change cover'),
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.music_note_outlined),
                          title: Text(_profileMusicName ?? 'Profile music'),
                          subtitle: Text(
                              _profileMusicPath == null
                                  ? 'Add a short track for visitors'
                                  : 'Uploaded and ready to play',
                              style: TextStyle(color: _P.muted, fontSize: 12)),
                          trailing: TextButton(
                            onPressed: _uploadingProfileMedia
                                ? null
                                : _pickProfileMusic,
                            child: Text(
                                _profileMusicPath == null ? 'Add' : 'Replace'),
                          ),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Use animated avatar'),
                          subtitle: Text(
                            _animatedAvatarPath == null
                                ? 'Choose a GIF to enable this'
                                : 'Animated GIFs are shown as uploaded',
                            style: TextStyle(color: _P.muted, fontSize: 12),
                          ),
                          value: _animatedAvatarEnabled &&
                              _animatedAvatarPath != null,
                          onChanged: _animatedAvatarPath == null
                              ? null
                              : (value) => setState(
                                  () => _animatedAvatarEnabled = value),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: _uploadingProfileMedia
                                ? null
                                : _pickAnimatedAvatar,
                            icon: const Icon(Icons.gif_box_outlined),
                            label: Text(_animatedAvatarPath == null
                                ? 'Choose animated GIF'
                                : 'Replace animated GIF'),
                          ),
                        ),
                        const SizedBox(height: 10),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.view_in_ar_outlined),
                          title: const Text('3D digital avatar'),
                          subtitle: Text(
                            (_digitalAvatar?.enabled ?? false)
                                ? 'Shown on your profile'
                                : 'Build a customizable avatar with reactions',
                            style:
                                const TextStyle(color: _P.muted, fontSize: 12),
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.push('/settings/digital-avatar'),
                        ),
                        const SizedBox(height: 24),
                        if (_error != null)
                          Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: SoftErrorBanner(message: _error!)),
                        const SizedBox(height: 22),
                        FilledButton(
                            onPressed:
                                _saving || _uploadingAvatar ? null : _save,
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
                  )),
      );
}

class _SettingsField extends StatefulWidget {
  const _SettingsField({
    required this.controller,
    required this.label,
    required this.icon,
    this.enabled = true,
    this.maxLength,
  });
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool enabled;
  final int? maxLength;

  @override
  State<_SettingsField> createState() => _SettingsFieldState();
}

class _SettingsFieldState extends State<_SettingsField> {
  @override
  Widget build(BuildContext context) => TextField(
        controller: widget.controller,
        obscureText: false,
        enabled: widget.enabled,
        maxLength: widget.maxLength,
        style: const TextStyle(color: _P.text),
        decoration: InputDecoration(
          labelText: widget.label,
          labelStyle: const TextStyle(color: _P.muted),
          prefixIcon: Icon(widget.icon, color: _P.muted),
          filled: true,
          fillColor: _P.surface,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: _P.primary, width: 1.5)),
        ),
      );
}
