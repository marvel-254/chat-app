import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../services/supabase.dart';
import '../../models/profile.dart';
import '../../ui/errors.dart';
import '../../widgets/responsive_app_shell.dart';
import '../../ui/states.dart';
import '../../widgets/cached_image.dart';

class ChatsSettingsScreen extends StatefulWidget {
  const ChatsSettingsScreen({super.key, this.loadProfile});

  final Future<Profile?> Function()? loadProfile;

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
  final List<(String, String, List<Color>)> _chatBackgroundOptions = [
    ('default', 'Default', [Color(0xFF1A1A2E), Color(0xFF1A1A2E)]),
    ('solid_dark', 'Solid Dark', [Color(0xFF121212), Color(0xFF121212)]),
    ('solid_light', 'Solid Light', [Color(0xFFF8F9FA), Color(0xFFF8F9FA)]),
    ('gradient_volt', 'Volt Gradient', [Color(0xFFD4FF00), Color(0xFF9BFF00)]),
    ('gradient_blue', 'Blue Gradient', [Color(0xFF3B82F6), Color(0xFF06B6D4)]),
    (
      'gradient_purple',
      'Purple Gradient',
      [Color(0xFF8B5CF6), Color(0xFFEC4899)]
    ),
  ];
  Duration? _defaultMessageExpiry;
  bool _saving = false;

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
      _chatBackground = profile?.chatBackground ?? 'default';
      _chatBackgroundImagePath = profile?.chatBackgroundImagePath;
      _defaultMessageExpiry = profile?.defaultMessageExpiry;
      if (_chatBackgroundImagePath != null) {
        _chatBackgroundImageUrl =
            await Supa.chatBackgroundUrl(_chatBackgroundImagePath!);
      }
      if (!mounted) return;
      _profileLoaded = true;
      setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _profileLoaded = false;
          _error = "We couldn't load your chat settings right now.";
          _loading = false;
        });
      }
    }
  }

  Future<void> _pickChatBackground() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1920,
        maxHeight: 1920,
      );
      if (file == null) return;
      final path =
          await Supa.uploadChatBackground(await file.readAsBytes(), file.name);
      final url = await Supa.chatBackgroundUrl(path);
      await Supa.updateChatBackground('custom', imagePath: path);
      Supa.notifyChatBackgroundChanged();
      if (mounted) {
        setState(() {
          _error = null;
          _chatBackground = 'custom';
          _chatBackgroundImagePath = path;
          _chatBackgroundImageUrl = url;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'We need a JPEG, PNG, WebP, or GIF under 10 MB for that background.');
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
        defaultMessageExpiry: _defaultMessageExpiry,
        clearDefaultMessageExpiry: _defaultMessageExpiry == null,
      );
      await Supa.updateChatBackground(
        _chatBackground,
        imagePath:
            _chatBackground == 'custom' ? _chatBackgroundImagePath : null,
      );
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
                            items: const [
                              DropdownMenuItem(value: null, child: Text('Off')),
                              DropdownMenuItem(
                                value: Duration(hours: 24),
                                child: Text('24 hours'),
                              ),
                              DropdownMenuItem(
                                value: Duration(days: 7),
                                child: Text('7 days'),
                              ),
                              DropdownMenuItem(
                                value: Duration(days: 30),
                                child: Text('30 days'),
                              ),
                            ],
                            onChanged: (value) =>
                                setState(() => _defaultMessageExpiry = value),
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
                            for (final option in _chatBackgroundOptions)
                              InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () async {
                                  setState(() => _chatBackground = option.$1);
                                  try {
                                    await Supa.updateChatBackground(option.$1);
                                    Supa.notifyChatBackgroundChanged();
                                  } catch (_) {}
                                },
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
                              onTap: _pickChatBackground,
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
                              onPressed: _saving ? null : _save,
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
