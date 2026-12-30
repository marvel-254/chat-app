import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../services/supabase.dart';
import '../../theme/app_colors.dart';
import '../../models/profile.dart';
import '../../ui/errors.dart';
import '../../widgets/responsive_app_shell.dart';
import '../../ui/states.dart';
import '../../widgets/cached_image.dart';

typedef ChatSettingsSave = Future<void> Function({
  Duration? defaultMessageExpiry,
  Duration? autoLockTimer,
  required bool clearDefaultMessageExpiry,
  required bool clearAutoLockTimer,
});

class ChatsSettingsScreen extends StatefulWidget {
  const ChatsSettingsScreen({
    super.key,
    this.loadProfile,
    this.loadChatBackgroundUrl,
    this.saveProfile,
  });

  final Future<Profile?> Function()? loadProfile;
  final Future<String> Function(String objectPath)? loadChatBackgroundUrl;
  final ChatSettingsSave? saveProfile;

  @override
  State<ChatsSettingsScreen> createState() => _ChatsSettingsScreenState();
}

class _ChatsSettingsScreenState extends State<ChatsSettingsScreen> {
  bool _loading = true;
  bool _profileLoaded = false;
  String? _error;
  String _chatBackground = 'default';
  String? _chatBackgroundImagePath;
  String? _chatBackgroundImageUrl;
  Duration? _defaultMessageExpiry;
  Duration? _autoLockTimer;
  bool _saving = false;
  bool _backgroundDirty = false;
  bool _backgroundBusy = false;
  static const Duration _profileLoadTimeout = Duration(seconds: 8);
  int _loadRevision = 0;
  int _backgroundRevision = 0;

  /// Keep the saved value visible even when it is not one of the preset
  /// durations. DropdownButtonFormField requires the initial value to be one
  /// of its items; otherwise an old saved interval can prevent this page from
  /// building at all.
  List<DropdownMenuItem<Duration?>> get _messageExpiryItems => _timerItems(
        <(Duration?, String)>[
          (null, 'Off'),
          (Duration(hours: 24), '24 hours'),
          (Duration(days: 7), '7 days'),
          (Duration(days: 30), '30 days'),
        ],
        _defaultMessageExpiry,
      );

  List<DropdownMenuItem<Duration?>> get _autoLockItems => _timerItems(
        <(Duration?, String)>[
          (null, 'Off'),
          (Duration(minutes: 1), '1 minute'),
          (Duration(minutes: 5), '5 minutes'),
          (Duration(minutes: 15), '15 minutes'),
          (Duration(minutes: 30), '30 minutes'),
          (Duration(hours: 1), '1 hour'),
        ],
        _autoLockTimer,
      );

  List<DropdownMenuItem<Duration?>> _timerItems(
    List<(Duration?, String)> options,
    Duration? current,
  ) {
    // Keep a saved non-preset value visible instead of making the dropdown
    // invalid when an older account has a custom interval.
    if (current != null && !options.any((option) => option.$1 == current)) {
      options.add((current, _formatMessageExpiry(current)));
    }
    return [
      for (final option in options)
        DropdownMenuItem(value: option.$1, child: Text(option.$2)),
    ];
  }

  static String _formatMessageExpiry(Duration value) {
    if (value.inDays > 0 && value.inSeconds == value.inDays * 86400) {
      final days = value.inDays;
      return '$days ${days == 1 ? 'day' : 'days'}';
    }
    if (value.inHours > 0 && value.inSeconds == value.inHours * 3600) {
      final hours = value.inHours;
      return '$hours ${hours == 1 ? 'hour' : 'hours'}';
    }
    if (value.inMinutes > 0 && value.inSeconds == value.inMinutes * 60) {
      final minutes = value.inMinutes;
      return '$minutes ${minutes == 1 ? 'minute' : 'minutes'}';
    }
    return '${value.inSeconds} seconds';
  }

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final revision = ++_loadRevision;
    final injectedLoader = widget.loadProfile != null;
    if (!_loading && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    String? owner;
    try {
      owner = injectedLoader ? null : Supa.currentUser?.id;
      if (!injectedLoader && owner == null) {
        throw StateError('Sign in again to load chat settings.');
      }
      final profileFuture = injectedLoader
          ? widget.loadProfile!()
          : Supa.getProfile(owner!);
      final profile = await profileFuture.timeout(_profileLoadTimeout);
      if (!mounted || revision != _loadRevision) return;
      // Never let a response for a previous account populate this screen. If
      // the account changed while mounted, leave a terminal retryable state
      // rather than spinning forever.
      if (!injectedLoader && Supa.currentUser?.id != owner) {
        throw StateError('Account changed while loading chat settings.');
      }

      final imagePath = profile?.chatBackgroundImagePath;
      final backgroundRevision = ++_backgroundRevision;
      setState(() {
        _chatBackground = profile?.chatBackground ?? 'default';
        _chatBackgroundImagePath = imagePath;
        _chatBackgroundImageUrl = null;
        _defaultMessageExpiry = profile?.defaultMessageExpiry;
        _autoLockTimer = profile?.autoLockTimer;
        _backgroundDirty = false;
        _backgroundBusy = false;
        _profileLoaded = true;
        _error = null;
        _loading = false;
      });

      // A signed image URL is only a preview. It must not hold the settings
      // form hostage when storage is slow, unavailable, or returns an error.
      if (imagePath != null && imagePath.isNotEmpty) {
        unawaited(
          _loadChatBackgroundImage(imagePath, backgroundRevision, owner),
        );
      }
    } catch (e) {
      if (!mounted || revision != _loadRevision) return;
      setState(() {
        _profileLoaded = false;
        _error = "We couldn't load your chat settings right now.";
        _loading = false;
      });
    }
  }

  Future<void> _loadChatBackgroundImage(
    String objectPath,
    int revision,
    String? owner,
  ) async {
    try {
      final url = await (widget.loadChatBackgroundUrl == null
          ? Supa.chatBackgroundUrl(objectPath)
          : widget.loadChatBackgroundUrl!(objectPath));
      if (!mounted ||
          revision != _backgroundRevision ||
          _chatBackgroundImagePath != objectPath ||
          (owner != null && Supa.currentUser?.id != owner)) {
        return;
      }
      setState(() => _chatBackgroundImageUrl = url);
    } catch (_) {
      // The settings themselves are already usable without the preview.
    }
  }

  Future<void> _selectChatBackground(String background) async {
    if (_backgroundBusy || _saving) return;
    final revision = ++_backgroundRevision;
    setState(() {
      _chatBackground = background;
      _backgroundDirty = true;
      _backgroundBusy = true;
      _error = null;
    });
    try {
      await Supa.updateChatBackground(background);
      if (!mounted || revision != _backgroundRevision) return;
      setState(() {
        _backgroundDirty = false;
        _backgroundBusy = false;
        if (background != 'custom') {
          _chatBackgroundImagePath = null;
          _chatBackgroundImageUrl = null;
        }
      });
      Supa.notifyChatBackgroundChanged();
    } catch (e) {
      if (!mounted || revision != _backgroundRevision) return;
      setState(() {
        _backgroundBusy = false;
        _error = friendlyErrorMessage(
          e,
          fallback: "We couldn't update that chat background.",
        );
      });
    }
  }

  Future<void> _pickChatBackground() async {
    if (_backgroundBusy || _saving) return;
    var revision = _backgroundRevision;
    setState(() => _backgroundBusy = true);
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1920,
        maxHeight: 1920,
      );
      if (file == null) return;
      // Invalidate the initial preview even when this upload uses the same
      // object path, so an older signing request cannot overwrite the new URL.
      revision = ++_backgroundRevision;
      final path =
          await Supa.uploadChatBackground(await file.readAsBytes(), file.name);
      final url = await (widget.loadChatBackgroundUrl == null
          ? Supa.chatBackgroundUrl(path)
          : widget.loadChatBackgroundUrl!(path));
      await Supa.updateChatBackground('custom', imagePath: path);
      if (!mounted || revision != _backgroundRevision) return;
      setState(() {
        _error = null;
        _chatBackground = 'custom';
        _chatBackgroundImagePath = path;
        _chatBackgroundImageUrl = url;
        _backgroundDirty = false;
      });
      Supa.notifyChatBackgroundChanged();
    } catch (_) {
      if (mounted && revision == _backgroundRevision) {
        setState(() => _error =
            'We need a JPEG, PNG, WebP, or GIF under 10 MB for that background.');
      }
    } finally {
      if (mounted && revision == _backgroundRevision) {
        setState(() => _backgroundBusy = false);
      }
    }
  }

  Future<void> _save() async {
    if (_loading || !_profileLoaded || _saving || _backgroundBusy) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final defaultMessageExpiry = _defaultMessageExpiry;
      final autoLockTimer = _autoLockTimer;
      final clearDefaultMessageExpiry = defaultMessageExpiry == null;
      final clearAutoLockTimer = autoLockTimer == null;
      if (widget.saveProfile == null) {
        await Supa.updateProfileDetails(
          defaultMessageExpiry: defaultMessageExpiry,
          autoLockTimer: autoLockTimer,
          clearDefaultMessageExpiry: clearDefaultMessageExpiry,
          clearAutoLockTimer: clearAutoLockTimer,
        );
      } else {
        await widget.saveProfile!(
          defaultMessageExpiry: defaultMessageExpiry,
          autoLockTimer: autoLockTimer,
          clearDefaultMessageExpiry: clearDefaultMessageExpiry,
          clearAutoLockTimer: clearAutoLockTimer,
        );
      }
      // Background choices are persisted when selected. Only write the
      // background again when that explicit selection needs a retry; saving
      // an unrelated timer must not overwrite a newer value from another device.
      if (_backgroundDirty) {
        await Supa.updateChatBackground(
          _chatBackground,
          imagePath:
              _chatBackground == 'custom' ? _chatBackgroundImagePath : null,
        );
        if (mounted) setState(() => _backgroundDirty = false);
        Supa.notifyChatBackgroundChanged();
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Chat settings saved.')));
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
  Widget build(BuildContext context) => ResponsiveAppShell(
        title: 'Chats',
        navIndex: 0, // Settings is no longer a primary nav destination
        showBottomNavigation: false,
        leading: IconButton(
            icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
        body: _loading
            ? const FormSkeleton(label: 'Loading chats')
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
                            'Could not load your chat settings',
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
                          Text('Message expiry',
                              style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 10),
                          DropdownButtonFormField<Duration?>(
                            initialValue: _defaultMessageExpiry,
                            decoration: const InputDecoration(
                              labelText: 'Default message timer',
                            ),
                            items: _messageExpiryItems,
                            onChanged: _saving || _backgroundBusy
                                ? null
                                : (value) => setState(
                                    () => _defaultMessageExpiry = value),
                          ),
                          const SizedBox(height: 24),
                          Text('Conversation auto-lock',
                              style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 10),
                          DropdownButtonFormField<Duration?>(
                            initialValue: _autoLockTimer,
                            decoration: const InputDecoration(
                              labelText: 'Auto-lock conversations',
                            ),
                            items: _autoLockItems,
                            onChanged: _saving || _backgroundBusy
                                ? null
                                : (value) => setState(
                                    () => _autoLockTimer = value),
                          ),
                          const SizedBox(height: 24),
                          Text('Chat background',
                              style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 10),
                          Wrap(spacing: 10, runSpacing: 10, children: [
                            for (final option in chatBackgroundOptions)
                              InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: _backgroundBusy || _saving
                                    ? null
                                    : () => _selectChatBackground(option.$1),
                                child: Container(
                                  width: 112,
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color:
                                        Theme.of(context).colorScheme.surface,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                        color: _chatBackground == option.$1
                                            ? Theme.of(context)
                                                .colorScheme
                                                .primary
                                            : Theme.of(context)
                                                .colorScheme
                                                .outline,
                                        width: _chatBackground == option.$1
                                            ? 2
                                            : 1),
                                  ),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                            height: 48,
                                            decoration: BoxDecoration(
                                              gradient: LinearGradient(
                                                  begin: Alignment.topLeft,
                                                  end: Alignment.bottomRight,
                                                  colors: option.$3),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            )),
                                        const SizedBox(height: 6),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                option.$2,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .onSurface,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                            ),
                                            if (_chatBackground == option.$1)
                                              Icon(Icons.check_circle_rounded,
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .primary,
                                                  size: 14),
                                          ],
                                        ),
                                      ]),
                                ),
                              ),
                            InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: _backgroundBusy || _saving
                                  ? null
                                  : _pickChatBackground,
                              child: Container(
                                width: 112,
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.surface,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                      color: _chatBackground == 'custom'
                                          ? Theme.of(context)
                                              .colorScheme
                                              .primary
                                          : Theme.of(context)
                                              .colorScheme
                                              .outline,
                                      width:
                                          _chatBackground == 'custom' ? 2 : 1),
                                ),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        height: 48,
                                        decoration: BoxDecoration(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .surfaceContainerHighest,
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          image: _chatBackgroundImageUrl == null
                                              ? null
                                              : DecorationImage(
                                                  image: cachedImageProvider(
                                                      _chatBackgroundImageUrl!),
                                                  fit: BoxFit.cover),
                                        ),
                                        child: _chatBackgroundImageUrl == null
                                            ? Center(
                                                child: Icon(
                                                    Icons
                                                        .add_photo_alternate_outlined,
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .onSurfaceVariant))
                                            : null,
                                      ),
                                      const SizedBox(height: 6),
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              _chatBackgroundImagePath == null
                                                  ? 'Upload image'
                                                  : 'My image',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onSurface,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                          if (_chatBackground == 'custom')
                                            Icon(Icons.check_circle_rounded,
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .primary,
                                                size: 14),
                                        ],
                                      ),
                                    ]),
                              ),
                            ),
                          ]),
                          const SizedBox(height: 24),
                          if (_error != null)
                            Padding(
                                padding: const EdgeInsets.only(top: 16),
                                child: SoftErrorBanner(message: _error!)),
                          const SizedBox(height: 22),
                          FilledButton(
                              onPressed:
                                  _saving || _backgroundBusy ? null : _save,
                              style: FilledButton.styleFrom(
                                backgroundColor:
                                    Theme.of(context).colorScheme.primary,
                                foregroundColor:
                                    Theme.of(context).colorScheme.onPrimary,
                                minimumSize: const Size.fromHeight(50),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14)),
                                textStyle: const TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.w700),
                              ),
                              child: _saving
                                  ? BroSpinner(
                                      size: 20,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onPrimary)
                                  : const Text('Save changes')),
                        ],
                      ),
                    ),
                  ),
      );
}
