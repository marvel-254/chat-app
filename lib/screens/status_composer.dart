import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../theme/app_colors.dart' as app_colors;
import 'package:video_player/video_player.dart';
import 'package:pro_image_editor/pro_image_editor.dart';

import '../navigation/app_destinations.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../services/status_video_preview.dart';

import '../services/status_feed.dart';
import '../services/status_framing.dart';
import '../services/status_media_meta.dart';
import '../services/supabase.dart';
import '../services/voice_note.dart';
import '../services/voice_note_codec.dart';
import '../ui/errors.dart';
import '../ui/states.dart';
import '../widgets/status_framing_sheet.dart';
import '../widgets/responsive_app_shell.dart';

const _moods = ['🔥', '😊', '💭', '🎉', '😴', '💪', '❤️', '✨'];

/// Background styling fields sent to `Supa.createStatus`.
///
/// `none` omits both fields; photo statuses never persist a background color.
@visibleForTesting
({String? backgroundStyle, String? backgroundColor}) statusStylePayload({
  required String backgroundStyle,
  required String? backgroundColor,
  required bool hasPhoto,
}) {
  final style = backgroundStyle == 'none' ? null : backgroundStyle;
  return (
    backgroundStyle: style,
    backgroundColor: style != null && !hasPhoto ? backgroundColor : null,
  );
}

class StatusComposerScreen extends StatefulWidget {
  const StatusComposerScreen({super.key, this.initialSource});

  /// `camera`, `gallery`, or `text`.
  final String? initialSource;

  @override
  State<StatusComposerScreen> createState() => _StatusComposerScreenState();
}

class _StatusComposerScreenState extends State<StatusComposerScreen> {
  final _text = TextEditingController();
  final _caption = TextEditingController();
  final _imageDescription = TextEditingController();
  final _picker = ImagePicker();
  Uint8List? _photo;
  String? _photoName;
  Uint8List? _video;
  String? _videoName;
  VideoPlayerController? _videoPreviewController;
  Uint8List? _voiceBytes;
  String? _voiceName;
  bool _recordingVoice = false;
  String? _mood;
  String _privacy = 'contacts';
  bool _posting = false;
  int _wash = 0;
  bool _picking = false;
  String _backgroundStyle = 'solid';
  String? _backgroundColor;
  String _textAlign = 'center';
  bool _editingPhoto = false;
  StatusFraming _framing = StatusFraming.identity;

  /// Selectable text-status backgrounds (#251). The chosen value is stored as
  /// `background_color` and rendered by the viewer with the same rules.
  static const _backgroundPresets = <String>[
    '#1E1E1E',
    '#7C3AED',
    '#DB2777',
    '#C2410C',
    '#0369A1',
    '#15803D',
  ];

  bool get _canPost => !_posting && ((_text.text.trim().isNotEmpty) || _caption.text.trim().isNotEmpty || _photo != null || _video != null || _voiceBytes != null || _mood != null);

  /// Preview decoration for the selected text-status appearance. Mirrors the
  /// viewer's `_wash` rules so what the creator sees matches what viewers get.
  BoxDecoration _previewDecoration(List<Color> wash) {
    final hex = _photo == null ? _backgroundColor : null;
    if (_backgroundStyle == 'none' || hex == null) {
      return BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: wash,
        ),
      );
    }
    final base = Color(int.parse('FF${hex.substring(1)}', radix: 16));
    if (_backgroundStyle == 'gradient') {
      return BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [base, base.withValues(alpha: 0.6)],
        ),
      );
    }
    return BoxDecoration(color: base);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  Future<void> _boot() async {
    switch (widget.initialSource) {
      case 'camera':
        await _pick(ImageSource.camera);
      case 'gallery':
        await _pick(ImageSource.gallery);
      default:
        break;
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _caption.dispose();
    _videoPreviewController?.dispose();
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    if (_picking) return;
    _picking = true;
    try {
      final file = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      // Keep the picked original as the draft immediately. If the editor is
      // cancelled, the creator still has a visible photo to preview or post;
      // only a successful edit replaces these bytes.
      setState(() {
        _photo = bytes;
        _photoName = file.name;
        _video = null;
        _voiceBytes = null;
        _framing = StatusFraming.identity;
      });
      await _openPhotoEditor(bytes, file.name);
    } catch (e) {
      if (!mounted) return;
      _toast(friendlyErrorMessage(e,
          fallback: "We couldn't open the camera. Try the gallery instead."));
    } finally {
      _picking = false;
    }
  }

  Future<void> _openPhotoEditor(Uint8List bytes, String fileName) async {
    if (!mounted) return;
    setState(() => _editingPhoto = true);
    try {
      // ProImageEditor accepts bytes directly so the editor works on web as
      // well as on mobile (no temp file / dart:io).
      final editedBytes = await Navigator.push<Uint8List>(
        context,
        MaterialPageRoute(
          builder: (_) => ProImageEditor.memory(
            bytes,
            callbacks: ProImageEditorCallbacks(
              onImageEditingComplete: (Uint8List editedBytes) async {
                Navigator.pop(context, editedBytes);
              },
              onCloseEditor: (EditorMode editorMode) {
                Navigator.pop(context);
              },
            ),
          ),
        ),
      );
      if (!mounted) return;
      if (editedBytes != null) {
        setState(() {
          _photo = editedBytes;
          _photoName = fileName;
          _video = null;
          _voiceBytes = null;
          _framing = StatusFraming.identity;
        });
        // After retouching, let the creator adjust framing/zoom before posting.
        await _openFramingSheet();
      }
    } finally {
      if (mounted) setState(() => _editingPhoto = false);
    }
  }

  /// Opens the framing editor for the current photo. Returns the adjusted
  /// framing (or null if the creator cancels/back out). The returned framing
  /// is kept in [_framing] and applied to the preview and persisted on post.
  Future<void> _openFramingSheet() async {
    final photo = _photo;
    if (photo == null || !mounted) return;
    final framing = await StatusFramingSheet.show(
      context,
      imageBytes: photo,
      initial: _framing,
    );
    if (!mounted) return;
    setState(() {
      _framing = framing ?? _framing;
    });
  }

  Future<void> _pickVideo() async {
    if (_picking) return;
    _picking = true;
    try {
      final file = await _picker.pickVideo(
        source: ImageSource.gallery,
        maxDuration: const Duration(seconds: 60),
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > 20 * 1024 * 1024) {
        _toast('That video is too large. Try a shorter one (max 20 MB).');
        return;
      }
      if (!mounted) return;
      _videoPreviewController?.dispose();
      final preview = buildVideoPreviewController(file);
      _videoPreviewController = preview;
      await preview.initialize().catchError((_) {
        // Preview playback is best-effort; the bytes above still upload.
      });
      if (!mounted) return;
      setState(() {
        _video = bytes;
        _videoName = file.name;
        _photo = null;
        _voiceBytes = null;
      });
    } catch (e) {
      if (!mounted) return;
      _toast(friendlyErrorMessage(e,
          fallback: "We couldn't open that video."));
    } finally {
      _picking = false;
    }
  }

  Future<void> _toggleVoiceRecord() async {
    if (_recordingVoice) {
      final result = await VoiceNoteService.stopToBytes();
      if (!mounted) return;
      setState(() {
        _recordingVoice = false;
        if (result != null) {
          _voiceBytes = result.bytes;
          _voiceName = statusVoiceNoteFilename(_voiceSeconds, result.mime);
        }
      });
      return;
    }
    final failure = await VoiceNoteService.start();
    if (!mounted) return;
    if (failure != null) {
      _toast(voiceNoteFailureMessage(failure));
      return;
    }
    _voiceStart = DateTime.now();
    setState(() => _recordingVoice = true);
  }

  int get _voiceSeconds =>
      _voiceStart == null ? 0 : DateTime.now().difference(_voiceStart!).inSeconds;
  DateTime? _voiceStart;

  Future<void> _post() async {
    if (!_canPost) return;
    setState(() => _posting = true);
    try {
      String? mediaPath;
      String? mediaType;
      if (_photo != null) {
        mediaPath = await Supa.uploadStatusMedia(
          _photo!,
          _photoName ?? 'status.jpg',
          kind: 'image',
        );
        mediaType = 'image';
      } else if (_video != null) {
        mediaPath = await Supa.uploadStatusMedia(
          _video!,
          _videoName ?? 'status.mp4',
          kind: 'video',
        );
        mediaType = 'video';
      } else if (_voiceBytes != null) {
        mediaPath = await Supa.uploadStatusMedia(
            _voiceBytes!, _voiceName ?? 'status.webm', kind: 'audio');
        mediaType = 'audio';
      }
      final body = _photo != null ? _caption.text.trim() : _text.text.trim();
      final desc = _photo != null ? _imageDescription.text.trim() : null;
      final style = statusStylePayload(
        backgroundStyle: _backgroundStyle,
        backgroundColor: _backgroundColor,
        hasPhoto: _photo != null,
      );
      await Supa.createStatus(
        content: body.isEmpty ? null : body,
        mediaPath: mediaPath,
        mediaType: mediaType,
        mood: _mood,
        privacy: _privacy,
        imageDescription: (desc != null && desc.isNotEmpty) ? desc : null,
        backgroundStyle: style.backgroundStyle,
        backgroundColor: style.backgroundColor,
        textAlign: _textAlign == 'center' ? null : _textAlign,
        mediaScale: _photo != null ? _framing.scale : 1.0,
        mediaOffsetX: _photo != null ? _framing.offsetX : 0.0,
        mediaOffsetY: _photo != null ? _framing.offsetY : 0.0,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Status posted')),
      );
      context.go('/status');
    } on ArgumentError catch (e) {
      if (!mounted) return;
      _toast(e.message);
    } catch (e) {
      if (!mounted) return;
      _toast(friendlyErrorMessage(e,
          fallback: "That status didn't post. Try again."));
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _privacyMenu() {
    return PopupMenuButton<String>(
      tooltip: 'Who can see this',
      initialValue: _privacy,
      onSelected: (value) => setState(() => _privacy = value),
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'everyone', child: Text('Everyone')),
        PopupMenuItem(value: 'contacts', child: Text('Contacts')),
        PopupMenuItem(value: 'close_friends', child: Text('Close friends')),
        PopupMenuItem(value: 'followers', child: Text('Followers')),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            const Icon(Icons.visibility_outlined, size: 18),
            const SizedBox(width: 6),
            Text(statusPrivacyLabel(_privacy),
                style: const TextStyle(fontSize: 13)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors =
        app_colors.StatusPalette.washes[_wash % app_colors.StatusPalette.washes.length];
    final composer = Stack(
      fit: StackFit.expand,
      children: [
        if (_video != null && _videoPreviewController != null && _videoPreviewController!.value.isInitialized)
          VideoPlayer(_videoPreviewController!)
        else if (_photo != null)
          Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: Transform.scale(
                  scale: _framing.scale,
                  alignment: Alignment.center,
                  child: Align(
                    alignment: Alignment(_framing.offsetX, _framing.offsetY),
                    child: Image.memory(
                      _photo!,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                    ),
                  ),
                ),
              ),
              if (!_editingPhoto)
                Positioned(
                  top: 12,
                  right: 12,
                  child: SafeArea(
                    child: CircleAvatar(
                      backgroundColor: Colors.black54,
                      radius: 18,
                      child: IconButton(
                        icon: const Icon(Icons.edit, color: Colors.white, size: 20),
                        onPressed: () => _openPhotoEditor(_photo!, _photoName ?? 'status.jpg'),
                        tooltip: 'Edit photo',
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (_photo == null && _video == null)
            DecoratedBox(
              key: const ValueKey('status-preview-background'),
              decoration: _previewDecoration(colors),
            ),
        Container(color: Colors.black.withValues(alpha: 0.18)),
        SafeArea(
          child: Column(
            children: [
              const Spacer(),
              if (_mood != null)
                Text(_mood!, style: const TextStyle(fontSize: 64)),
              if (_photo == null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: TextField(
                    controller: _text,
                    maxLength: 280,
                    maxLines: 6,
                    textAlign: _textAlign == 'center'
                        ? TextAlign.center
                        : _textAlign == 'left'
                            ? TextAlign.left
                            : TextAlign.right,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                    ),
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      counterText: '',
                      hintText: 'Tap to write…',
                      hintStyle: TextStyle(color: Colors.white54, fontSize: 24),
                      border: InputBorder.none,
                    ),
                  ),
                ),
              const Spacer(),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  Tooltip(
                    message: 'Background style',
                    child: PopupMenuButton<String>(
                      initialValue: _backgroundStyle,
                      onSelected: (v) => setState(() {
                        _backgroundStyle = v;
                        if (v == 'none') _backgroundColor = null;
                      }),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'solid', child: Text('Solid')),
                        PopupMenuItem(value: 'gradient', child: Text('Gradient')),
                        PopupMenuItem(value: 'none', child: Text('None')),
                      ],
                      child: CircleAvatar(
                        radius: 18,
                        backgroundColor: Colors.black38,
                        child: Icon(
                          _backgroundStyle == 'solid'
                              ? Icons.format_color_fill
                              : _backgroundStyle == 'gradient'
                                  ? Icons.gradient
                                  : Icons.format_color_reset,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                  Tooltip(
                    message: 'Text alignment',
                    child: PopupMenuButton<String>(
                      initialValue: _textAlign,
                      onSelected: (v) => setState(() => _textAlign = v),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'center', child: Text('Center')),
                        PopupMenuItem(value: 'left', child: Text('Left')),
                        PopupMenuItem(value: 'right', child: Text('Right')),
                      ],
                      child: CircleAvatar(
                        radius: 18,
                        backgroundColor: Colors.black38,
                        child: Icon(
                          _textAlign == 'center'
                              ? Icons.format_align_center
                              : _textAlign == 'left'
                                  ? Icons.format_align_left
                                  : Icons.format_align_right,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                  if (_photo == null && _backgroundStyle != 'none')
                    for (final hex in _backgroundPresets)
                      Tooltip(
                        message: 'Background $hex',
                        child: Semantics(
                          button: true,
                          selected: _backgroundColor == hex,
                          label: 'Background $hex',
                          child: InkWell(
                            key: ValueKey('status-bg-$hex'),
                            customBorder: const CircleBorder(),
                            onTap: () => setState(
                              () => _backgroundColor =
                                  _backgroundColor == hex ? null : hex,
                            ),
                            child: SizedBox(
                              width: 48,
                              height: 48,
                              child: Center(
                                child: Container(
                                  width: 30,
                                  height: 30,
                                  decoration: BoxDecoration(
                                    color: Color(
                                      int.parse(
                                        'FF${hex.substring(1)}',
                                        radix: 16,
                                      ),
                                    ),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: _backgroundColor == hex
                                          ? Colors.white
                                          : Colors.white30,
                                      width: _backgroundColor == hex ? 3 : 1,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  for (final mood in _moods)
                    Tooltip(
                      message: 'Add mood',
                      child: InkWell(
                        onTap: () => setState(
                          () => _mood = _mood == mood ? null : mood,
                        ),
                        customBorder: const CircleBorder(),
                        hoverColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
                        focusColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.16),
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _mood == mood
                                  ? Theme.of(context).colorScheme.primary
                                  : Colors.transparent,
                              width: 2,
                            ),
                          ),
                          child: CircleAvatar(
                            radius: 20,
                            backgroundColor: _mood == mood
                                ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.35)
                                : Colors.black38,
                            child: Text(
                              mood,
                              style: const TextStyle(fontSize: 18),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (_photo != null) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    controller: _caption,
                    maxLength: 140,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: 'Add a caption',
                      hintStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                      filled: true,
                      fillColor: Theme.of(context).colorScheme.surface.withValues(alpha: 0.92),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    controller: _imageDescription,
                    maxLength: 200,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: 'Image description (for accessibility)',
                      hintStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                      filled: true,
                      fillColor: Theme.of(context).colorScheme.surface.withValues(alpha: 0.92),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.start,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    IconButton.filledTonal(
                      tooltip: 'Camera',
                      onPressed: () => _pick(ImageSource.camera),
                      icon: const Icon(Icons.photo_camera_outlined),
                    ),
                    IconButton.filledTonal(
                      tooltip: 'Gallery',
                      onPressed: () => _pick(ImageSource.gallery),
                      icon: const Icon(Icons.photo_outlined),
                    ),
                    IconButton.filledTonal(
                      tooltip: 'Video',
                      onPressed: _pickVideo,
                      icon: const Icon(Icons.videocam_outlined),
                    ),
                    if (_photo == null && _video == null) ...[
                      IconButton.filledTonal(
                        tooltip: _recordingVoice
                            ? 'Stop recording'
                            : 'Voice note',
                        onPressed: _toggleVoiceRecord,
                        icon: Icon(
                          _recordingVoice
                              ? Icons.stop_circle_outlined
                              : Icons.mic_none,
                          color: _recordingVoice
                              ? const Color(0xFFFF7777)
                              : null,
                        ),
                      ),
                    ],
                    if (_photo == null && _video == null) ...[
                      IconButton.filledTonal(
                        tooltip: 'Change colour',
                        onPressed: () => setState(
                          () => _wash = (_wash + 1) %
                              app_colors.StatusPalette.washes.length,
                        ),
                        icon: const Icon(Icons.palette_outlined),
                      ),
                    ],
                    FilledButton.icon(
                      onPressed: _canPost ? _post : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.primary,
                        foregroundColor: Theme.of(context).colorScheme.onPrimary,
                        disabledBackgroundColor: Colors.white24,
                      ),
                      icon: _posting
                          ? BroSpinner(
                              size: 16,
                              color: Theme.of(context).colorScheme.onPrimary,
                            )
                          : const Icon(Icons.send),
                      label: const Text(
                        'Post',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                'Visible to ${statusPrivacyLabel(_privacy).toLowerCase()} · $statusLifetimeHours hours',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ],
    );

    return ResponsiveAppShell(
      title: 'New status',
      subtitle: 'Share a moment with your people',
      navIndex: AppNav.status,
      showBottomNavigation: false,
      leading: IconButton(
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
        onPressed: () => Navigator.of(context).pop(),
      ),
      actions: [_privacyMenu()],
      body: LayoutBuilder(builder: (context, constraints) {
        if (constraints.maxWidth < app_colors.desktopBreakpoint) {
          return composer;
        }
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: SizedBox(
              height: constraints.maxHeight * 0.88,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.5),
                    ),
                  ),
                  child: composer,
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}
