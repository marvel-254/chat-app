import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pro_image_editor/pro_image_editor.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/post.dart';
import '../../services/connection_monitor.dart';
import '../../services/posts.dart';
import '../../services/posts_draft.dart';
import '../../services/link_preview_service.dart';
import '../../services/private_media_cache.dart';
import '../../services/supabase.dart';
import '../../ui/errors.dart';
import '../../widgets/cached_image.dart';
import '../posts_theme.dart';

/// Create / edit post composer: multi-image pick/preview/reorder/remove,
/// crop + aspect ratio, alt text, caption, visibility, encrypted draft
/// save/restore, upload progress, cancellation, retry and duplicate guard.
///
/// Validation lives in [ComposerValidation] so it can be unit-tested without
/// widgets or platform channels.
class PostComposerScreen extends StatefulWidget {
  const PostComposerScreen({
    super.key,
    this.initialSource,
    this.editPost,
  });

  /// Optional routing source hint (e.g. 'profile', 'status').
  final String? initialSource;

  /// When set, the composer edits an existing post's caption/alt/visibility
  /// and displays its existing media (read-only).
  final BroPost? editPost;

  @override
  State<PostComposerScreen> createState() => _PostComposerScreenState();
}

class _PostComposerScreenState extends State<PostComposerScreen> {
  final _picker = ImagePicker();
  final _caption = TextEditingController();
  final _altText = TextEditingController();
  Timer? _draftDebounce;
  Timer? _linkPreviewDebounce;
  int _linkPreviewGeneration = 0;

  final List<_DraftImage> _images = [];
  /// Uploaded paths retained across a failed publish so retry resumes rather
  /// than re-uploading (and duplicating) completed media objects.
  final List<PostMedia> _uploaded = [];
  List<String?> _editUrls = const [];
  String _visibility = 'everyone';
  bool _posting = false;
  bool _cancelled = false;
  double _progress = 0; // 0..1 across uploads
  String? _error;
  String? _restoredDraftAt;
  /// Fingerprint of the submitted media set for duplicate-guard.
  String? _submittedFingerprint;
  bool _disposed = false;
  int _publishGeneration = 0;
  int _draftRevision = 0;
  StorageRetryController? _cancelController;

  String? _meId() {
    try {
      return Supa.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  /// Link preview state
  LinkPreview? _urlPreview;
  bool _isFetchingPreview = false;

  bool get _isEdit => widget.editPost != null;

  bool get _canPost => !_posting &&
      (_isEdit || _images.isNotEmpty) &&
      _caption.text.trim().length <= 2200;

  @override
  void initState() {
    super.initState();
    if (_isEdit) {
      final post = widget.editPost!;
      _caption.text = post.caption ?? '';
      _altText.text = post.imageDescription ?? '';
      _visibility = post.visibility;
      _resolveEditUrls();
    } else {
      _restoreDraft();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _draftDebounce?.cancel();
    _linkPreviewDebounce?.cancel();
    _linkPreviewGeneration++;
    _publishGeneration++;
    _cancelController?.cancel();
    _caption.dispose();
    _altText.dispose();
    super.dispose();
  }

  Future<void> _resolveEditUrls() async {
    final post = widget.editPost;
    if (post == null) return;
    try {
      final urls = await PostsApi.postMediaUrls(post.media);
      if (!_disposed && mounted) setState(() => _editUrls = urls);
    } catch (_) {}
  }

  Future<void> _restoreDraft() async {
    final revision = _draftRevision;
    final draft = await PostsDraftStore.load();
    if (_disposed || !mounted || draft == null ||
        revision != _draftRevision) return;
    if (_images.isNotEmpty || _caption.text.isNotEmpty) return;
    setState(() {
      _caption.text = draft.caption;
      _altText.text = draft.imageDescription;
      _visibility = draft.visibility;
      _images.clear();
      for (var i = 0; i < draft.images.length; i++) {
        _images.add(_DraftImage(draft.images[i],
            i < draft.names.length ? draft.names[i] : 'photo.jpg'));
      }
      _restoredDraftAt = 'Draft restored';
    });
  }

  void _scheduleDraftSave() {
    if (_isEdit) return;
    _draftRevision++;
    _draftDebounce?.cancel();
    _draftDebounce = Timer(const Duration(milliseconds: 800), () {
      unawaited(PostsDraftStore.save(
        caption: _caption.text,
        visibility: _visibility,
        imageDescription: _altText.text,
        images: [for (final i in _images) i.bytes],
        names: [for (final i in _images) i.name],
      ));
    });
  }

  Future<void> _discardDraft() async {
    if (_posting) return;
    _draftRevision++;
    _draftDebounce?.cancel();
    await PostsDraftStore.clear();
    if (!mounted || _disposed) return;
    setState(() {
      _images.clear();
      _uploaded.clear();
      _caption.clear();
      _altText.clear();
      _visibility = 'everyone';
      _restoredDraftAt = null;
      _error = null;
    });
  }

  void _scheduleLinkPreview() {
    _linkPreviewDebounce?.cancel();
    final generation = ++_linkPreviewGeneration;
    final text = _caption.text.trim();
    final match = RegExp(r'https?://[^\s]+').firstMatch(text);
    if (match == null) {
      if (!mounted || _disposed) return;
      setState(() {
        _urlPreview = null;
        _isFetchingPreview = false;
      });
      return;
    }
    _linkPreviewDebounce = Timer(const Duration(milliseconds: 350), () {
      unawaited(_fetchLinkPreview(generation: generation));
    });
  }

  Future<void> _fetchLinkPreview({int? generation}) async {
    _linkPreviewDebounce?.cancel();
    final request = generation ?? ++_linkPreviewGeneration;
    if (request != _linkPreviewGeneration || !mounted || _disposed) return;
    final text = _caption.text.trim();
    final match = RegExp(r'https?://[^\s]+').firstMatch(text);
    if (match == null) {
      setState(() {
        _urlPreview = null;
        _isFetchingPreview = false;
      });
      return;
    }
    setState(() => _isFetchingPreview = true);
    final url = match.group(0) ?? '';
    try {
      final preview =
          await LinkPreviewService.instance.fetch(url, userId: _meId());
      if (!mounted || _disposed || request != _linkPreviewGeneration) return;
      setState(() {
        _urlPreview = preview;
        _isFetchingPreview = false;
      });
    } catch (_) {
      if (!mounted || _disposed || request != _linkPreviewGeneration) return;
      setState(() {
        _urlPreview = null;
        _isFetchingPreview = false;
      });
    }
  }

  String get _fingerprint =>
      _images.map((e) => '${e.name}:${e.bytes.length}:${e.bytes.hashCode}').join('|');

  Future<void> _pick() async {
    if (_posting) return;
    _draftRevision++;
    final remaining =
        (PostsApi.maxImagesPerPost - _images.length).clamp(0, 10).toInt();
    if (remaining <= 0) return;
    try {
      final files = await _picker.pickMultiImage(
        maxWidth: 1600,
        imageQuality: 85,
        limit: remaining,
      );
      if (!mounted || _disposed || files.isEmpty) return;
      final available =
          (PostsApi.maxImagesPerPost - _images.length).clamp(0, 10).toInt();
      if (available <= 0) return;
      final selected = files.take(available).toList();
      final contents = await Future.wait(
        selected.map((file) => file.readAsBytes()),
      );
      if (!mounted || _disposed) return;
      setState(() {
        for (var i = 0; i < selected.length; i++) {
          _images.add(_DraftImage(contents[i], selected[i].name));
        }
        _uploaded.clear();
        _submittedFingerprint = null;
        _error = null;
      });
      _scheduleDraftSave();
    } catch (e) {
      if (!mounted || _disposed) return;
      _snack(friendlyErrorMessage(e, fallback: 'Could not open that photo.'));
    }
  }

  void _remove(int index) {
    if (_posting || index < 0 || index >= _images.length) return;
    setState(() {
      _images.removeAt(index);
      _uploaded.clear();
    });
    _scheduleDraftSave();
  }

  void _move(int from, int to) {
    if (_posting || from == to || from < 0 || to < 0 ||
        from >= _images.length || to >= _images.length) {
      return;
    }
    setState(() {
      final img = _images.removeAt(from);
      _images.insert(to, img);
      _uploaded.clear();
    });
    _scheduleDraftSave();
  }

  /// Crop + aspect-ratio editing powered by the app's existing image editor.
  Future<void> _crop(int index, {double? ratio}) async {
    if (_posting || index < 0 || index >= _images.length) return;
    _draftRevision++;
    final original = _images[index];
    final ratios = ratio == null
        ? const <AspectRatioItem>[]
        : [
            const AspectRatioItem(text: 'Free', value: -1),
            AspectRatioItem(text: 'Selected', value: ratio),
          ];
    final edited = await Navigator.push<Uint8List>(
      context,
      MaterialPageRoute(
        builder: (_) => ProImageEditor.memory(
          original.bytes,
          configs: ProImageEditorConfigs(
            cropRotateEditor: CropRotateEditorConfigs(
              aspectRatios: ratios.isEmpty
                  ? const [
                      AspectRatioItem(text: 'Free', value: -1),
                      AspectRatioItem(text: 'Original', value: 0.0),
                      AspectRatioItem(text: '1:1', value: 1.0),
                      AspectRatioItem(text: '4:5', value: 4.0 / 5.0),
                      AspectRatioItem(text: '16:9', value: 16.0 / 9.0),
                    ]
                  : ratios,
            ),
          ),
          callbacks: ProImageEditorCallbacks(
            onImageEditingComplete: (bytes) async {
              Navigator.pop(context, bytes);
            },
            onCloseEditor: (_) => Navigator.pop(context),
          ),
        ),
      ),
    );
    if (_disposed || !mounted || edited == null) return;
    final currentIndex = _images.indexOf(original);
    if (currentIndex < 0) return;
    setState(() {
      _images[currentIndex] =
          _DraftImage(edited, 'photo_${currentIndex + 1}.jpg');
      _uploaded.clear();
      _submittedFingerprint = null; // media changed: allow a fresh publish
    });
    _scheduleDraftSave();
  }

  Future<void> _cancelUpload() async {
    final controller = _cancelController;
    if (controller == null) return;
    _cancelled = true;
    _publishGeneration++;
    controller.cancel();
    _cancelController = null;
    if (!mounted || _disposed) return;
    setState(() {
      _posting = false;
      _progress = 0;
      _error = 'Upload cancelled. Your photos are still here — try again.';
    });
  }

  Future<void> _post() async {
    if (!mounted || _disposed || _posting) return;
    if (_canPost && _submittedFingerprint == _fingerprint) {
      _snack('This post is already being published.');
      return;
    }
    final validation = ComposerValidation.validate(
      imageCount: _images.length,
      caption: _caption.text,
      requireImages: !_isEdit,
    );
    if (validation != null) {
      setState(() => _error = validation);
      return;
    }
    if (!ConnectionMonitor.isOnline.value) {
      _snack("You're offline — connect to publish.");
      return;
    }
    final generation = ++_publishGeneration;
    setState(() {
      _posting = true;
      _cancelled = false;
      _error = null;
      _progress = _isEdit || _images.isEmpty
          ? 0
          : _uploaded.length / _images.length;
    });

    final controller = StorageRetryController();
    _cancelController = controller;

    try {
      if (_isEdit) {
        await PostsApi.updatePost(
          widget.editPost!.id,
          caption: _caption.text.trim().isEmpty ? null : _caption.text.trim(),
          clearCaption: _caption.text.trim().isEmpty,
          imageDescription: _altText.text.trim().isEmpty
              ? null
              : _altText.text.trim(),
          clearImageDescription: _altText.text.trim().isEmpty,
          visibility: _visibility,
        );
        if (generation != _publishGeneration || !mounted || _disposed) return;
        Navigator.of(context).pop(widget.editPost!.id);
        return;
      }

      // Resume from already-uploaded images on retry so we never duplicate
      // storage objects when one later upload or the DB insert fails.
      for (var i = _uploaded.length; i < _images.length; i++) {
        if (generation != _publishGeneration || _cancelled || _disposed) return;
        final img = _images[i];
        final objectPath = await PostsApi.uploadPostImage(
          img.bytes,
          img.name,
          retryController: controller,
        );
        if (generation != _publishGeneration || _cancelled || _disposed) {
          // This object belongs to a stale operation and was not added to the
          // retry list, so remove it rather than leaking storage.
          unawaited(PostsApi.deletePostMedia([PostMedia(path: objectPath)]));
          return;
        }
        _uploaded.add(PostMedia(path: objectPath, width: null, height: null));
        if (mounted) setState(() => _progress = (i + 1) / _images.length);
      }
      if (generation != _publishGeneration || _cancelled || _disposed) return;
      // From this point the insert cannot be cancelled halfway through.
      _cancelController = null;
      final newId = await PostsApi.createPost(
        media: _uploaded,
        caption: _caption.text.trim().isEmpty ? null : _caption.text.trim(),
        imageDescription:
            _altText.text.trim().isEmpty ? null : _altText.text.trim(),
        visibility: _visibility,
      );
      if (generation != _publishGeneration || !mounted || _disposed) return;
      _submittedFingerprint = _fingerprint;
      _draftDebounce?.cancel();
      try {
        await PostsDraftStore.clear();
      } catch (_) {
        // The post is already created; a draft cleanup failure must not cause
        // a retry that could publish a duplicate.
      }
      if (generation != _publishGeneration || !mounted || _disposed) return;
      Navigator.of(context).pop(newId);
    } catch (e) {
      if (generation != _publishGeneration || !mounted || _disposed ||
          _cancelled) return;
      setState(() {
        _error = friendlyErrorMessage(e,
            fallback: "Couldn't publish. Your photos are still here — try again.");
        _posting = false;
      });
    } finally {
      if (identical(_cancelController, controller)) _cancelController = null;
    }
  }

  void _snack(String msg) {
    if (!mounted || _disposed) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final edit = widget.editPost;
    return Scaffold(
      appBar: AppBar(
        title: Text(edit == null ? 'New post' : 'Edit post'),
        actions: [
          if (_posting && !_isEdit && _cancelController != null)
            IconButton(
              tooltip: 'Cancel upload',
              onPressed: _cancelUpload,
              icon: const Icon(Icons.close),
            ),
          TextButton(
            onPressed: _canPost ? _post : null,
            child: _posting
                ? const Text('Publishing…')
                : Text(
                    edit == null ? 'Share' : 'Save',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_error != null)
              _ErrorBanner(
                message: _error!,
                onRetry: _posting ? null : _post,
              ),
            if (_restoredDraftAt != null && !_isEdit)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Row(
                  children: [
                    Icon(Icons.drafts_outlined,
                        size: 16, color: PostsTokens.accent(context)),
                    const SizedBox(width: 6),
                    Text(_restoredDraftAt!,
                        style: TextStyle(
                            color: PostsTokens.muted(context), fontSize: 12)),
                    const Spacer(),
                    TextButton(
                      onPressed: _discardDraft,
                      child: const Text('Discard draft'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  if (edit != null) ...[
                    _ExistingMediaPreview(
                      media: edit.media,
                      displayUrls: _editUrls,
                      cacheAccountId: _meId(),
                    ),
                    const SizedBox(height: 12),
                  ] else if (_images.isNotEmpty) ...[
                    _ImageGrid(
                      images: _images,
                      onAdd: _pick,
                      onRemove: _remove,
                      onMove: _move,
                      onCrop: _crop,
                      posting: _posting,
                    ),
                    const SizedBox(height: 10),
                    _AspectRatioBar(
                      enabled: !_posting,
                      onSelected: (ratio) => _crop(0, ratio: ratio),
                    ),
                    const SizedBox(height: 12),
                  ] else
                    _EmptyPhotos(onTap: _pick),
                  TextField(
                    controller: _caption,
                    maxLines: 5,
                    maxLength: 2200,
                    enabled: !_posting,
                    onChanged: (_) {
                      setState(() {});
                      _scheduleDraftSave();
                      _scheduleLinkPreview();
                    },
                    decoration: InputDecoration(
                      hintText: 'Write a caption…',
                      border: InputBorder.none,
                      counterText: '',
                      suffix: _CharCounter(
                        remaining: 2200 - _caption.text.trim().length,
                        max: 2200,
                        color: PostsTokens.muted(context),
                      ),
                    ),
                  ),
                  _LinkPreviewDisplay(
                    urlPreview: _urlPreview,
                    isFetching: _isFetchingPreview,
                    onRefresh: _fetchLinkPreview,
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _altText,
                    maxLines: 2,
                    maxLength: 2000,
                    enabled: !_posting,
                    onChanged: (_) => _scheduleDraftSave(),
                    decoration: InputDecoration(
                      hintText: 'Describe your photo (alt text)…',
                      prefixIcon: const Icon(Icons.accessibility_new_outlined,
                          size: 18),
                      border: InputBorder.none,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _VisibilityPicker(
                    value: _visibility,
                    enabled: !_posting,
                    onChanged: (v) {
                      setState(() => _visibility = v);
                      _scheduleDraftSave();
                    },
                  ),
                  if (_posting) ...[
                    const SizedBox(height: 16),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: _progress,
                        minHeight: 6,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        '${(_progress * 100).round()}% uploaded',
                        style: TextStyle(
                            color: PostsTokens.muted(context), fontSize: 12),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Pure validation (unit-tested)
// ---------------------------------------------------------------------------

class _CharCounter extends StatelessWidget {
  const _CharCounter({
    required this.remaining,
    required this.max,
    required this.color,
  });

  final int remaining;
  final int max;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Text(
        '$remaining',
        semanticsLabel: '$remaining of $max characters remaining',
        style: TextStyle(
          color: remaining <= 100 ? Colors.red : color,
          fontSize: 11,
          height: 1.2,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Pure validation (unit-tested)
// ---------------------------------------------------------------------------

class ComposerValidation {
  @visibleForTesting
  static String? validate({
    required int imageCount,
    required String caption,
    bool requireImages = true,
  }) {
    if (requireImages && imageCount <= 0) return 'Add at least one photo.';
    if (imageCount > PostsApi.maxImagesPerPost) {
      return 'You can attach up to ${PostsApi.maxImagesPerPost} photos.';
    }
    final trimmed = caption.trim();
    if (trimmed.length > 2200) {
      return 'Captions are limited to 2200 characters.';
    }
    return null;
  }
}

class _DraftImage {
  _DraftImage(this.bytes, this.name);
  final Uint8List bytes;
  final String name;
}

class _ExistingMediaPreview extends StatelessWidget {
  const _ExistingMediaPreview({
    required this.media,
    required this.displayUrls,
    required this.cacheAccountId,
  });

  final List<PostMedia> media;
  final List<String?> displayUrls;
  final String? cacheAccountId;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 120,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: media.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final url = i < displayUrls.length ? displayUrls[i] : null;
          return ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 120,
              height: 120,
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: url == null
                  ? const Center(child: Icon(Icons.photo_outlined))
                  : CachedImage(
                      url: url,
                      width: 120,
                      height: 120,
                      fit: BoxFit.cover,
                      maxWidthDiskCache: 360,
                      cacheKey: privateMediaCacheKey(
                        accountId: cacheAccountId,
                        bucket: 'post-media',
                        objectPath: media[i].path,
                        variant: 'thumb',
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }
}

class _AspectRatioBar extends StatelessWidget {
  const _AspectRatioBar({required this.enabled, required this.onSelected});

  final bool enabled;
  final void Function(double) onSelected;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(Icons.crop_outlined,
            size: 16, color: PostsTokens.muted(context)),
        const SizedBox(width: 8),
        Text('Crop',
            style: TextStyle(color: PostsTokens.muted(context), fontSize: 12)),
        const SizedBox(width: 8),
        for (final (label, ratio) in const [
          ('1:1', 1.0),
          ('4:5', 4.0 / 5.0),
          ('16:9', 16.0 / 9.0),
        ])
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ActionChip(
              label: Text(label,
                  style: TextStyle(
                      color: PostsTokens.text(context), fontSize: 12)),
              onPressed: enabled ? () => onSelected(ratio) : null,
              visualDensity: VisualDensity.compact,
            ),
          ),
      ],
    );
  }
}

class _ImageGrid extends StatelessWidget {
  const _ImageGrid({
    required this.images,
    required this.onAdd,
    required this.onRemove,
    required this.onMove,
    required this.onCrop,
    required this.posting,
  });

  final List<_DraftImage> images;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;
  final void Function(int, int) onMove;
  final void Function(int) onCrop;
  final bool posting;

  @override
  Widget build(BuildContext context) {
    final showAdd = !posting && images.length < PostsApi.maxImagesPerPost;
    return SizedBox(
      height: 112,
      child: ReorderableListView.builder(
        scrollDirection: Axis.horizontal,
        buildDefaultDragHandles: false,
        onReorderItem: (oldI, newI) =>
            onMove(oldI, newI > oldI ? newI - 1 : newI),
        padding: const EdgeInsets.only(bottom: 8),
        itemCount: images.length + (showAdd ? 1 : 0),
        itemBuilder: (context, i) {
          if (i == images.length) return _AddTile(onTap: onAdd);
          final img = images[i];
          return ReorderableDragStartListener(
            key: ValueKey('draft-image-$i'),
            index: i,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(
                      img.bytes,
                      width: 96,
                      height: 96,
                      fit: BoxFit.cover,
                    ),
                  ),
                  if (!posting) ...[
                    Positioned(
                      top: 4,
                      left: 4,
                      child: IconButton(
                        tooltip: 'Crop photo',
                        icon: const Icon(Icons.crop, size: 15),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black54,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.all(2),
                          minimumSize: const Size(28, 28),
                        ),
                        onPressed: () => onCrop(i),
                      ),
                    ),
                    Positioned(
                      top: 4,
                      right: 4,
                      child: IconButton(
                        tooltip: 'Remove',
                        icon: const Icon(Icons.close, size: 16),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black54,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.all(2),
                          minimumSize: const Size(28, 28),
                        ),
                        onPressed: () => onRemove(i),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 96,
        height: 96,
        decoration: BoxDecoration(
          color: Theme.of(context)
              .colorScheme
              .surfaceContainerHighest
              .withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: PostsTokens.hairline(context)),
        ),
        child: const Center(child: Icon(Icons.add_a_photo_outlined)),
      ),
    );
  }
}

class _EmptyPhotos extends StatelessWidget {
  const _EmptyPhotos({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: OutlinedButton.icon(
        onPressed: onTap,
        icon: const Icon(Icons.photo_library_outlined),
        label: const Text('Add photos'),
      ),
    );
  }
}

class _VisibilityPicker extends StatelessWidget {
  const _VisibilityPicker({
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final String value;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(Icons.visibility_outlined,
            size: 18, color: PostsTokens.muted(context)),
        const SizedBox(width: 8),
        Text('Visible to', style: TextStyle(color: PostsTokens.muted(context))),
        const SizedBox(width: 8),
        DropdownButton<String>(
          value: value,
          isDense: true,
          onChanged: enabled
              ? (v) => v != null ? onChanged(v) : null
              : null,
          items: const [
            DropdownMenuItem(value: 'everyone', child: Text('Everyone')),
            DropdownMenuItem(value: 'followers', child: Text('Followers')),
            DropdownMenuItem(value: 'close_friends', child: Text('Close friends')),
            DropdownMenuItem(value: 'only_me', child: Text('Only me')),
          ],
        ),
      ],
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: Theme.of(context).colorScheme.errorContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                  fontSize: 13),
            ),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Link preview display in composer
// ---------------------------------------------------------------------------

class _LinkPreviewDisplay extends StatelessWidget {
  const _LinkPreviewDisplay({
    required this.urlPreview,
    required this.isFetching,
    required this.onRefresh,
  });

  final LinkPreview? urlPreview;
  final bool isFetching;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    if (urlPreview == null || urlPreview!.title.isEmpty) {
      return const SizedBox.shrink();
    }

    final color = Theme.of(context).colorScheme.primary;
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          // Preview image (if available)
          if (urlPreview!.imageUrl.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Image.network(
                urlPreview!.imageUrl,
                width: 40,
                height: 40,
                fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Icon(
                  Icons.link,
                  size: 40,
                  color: PostsTokens.muted(context),
                ),
              ),
            ),
          const SizedBox(width: 8),
          // Text preview
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  urlPreview!.title,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    overflow: TextOverflow.ellipsis,
                  ),
                  maxLines: 1,
                ),
                const SizedBox(height: 2),
                Text(
                  urlPreview!.description,
                  style: TextStyle(
                    color: PostsTokens.muted(context),
                    fontSize: 10,
                    overflow: TextOverflow.ellipsis,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (isFetching)
            const Padding(
              padding: EdgeInsets.only(left: 4),
              child: SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
        ],
      ),
    );
  }
}