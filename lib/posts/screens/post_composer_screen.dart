import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/post.dart';
import '../../services/connection_monitor.dart';
import '../../services/posts.dart';
import '../../ui/errors.dart';
import '../posts_theme.dart';

/// Create-post composer: multi-image pick/preview/reorder/remove, caption,
/// visibility, upload progress, error/retry, and a duplicate-publish guard.
///
/// Validation lives in [ComposerValidation] so it can be unit-tested without
/// widgets or platform channels.
class PostComposerScreen extends StatefulWidget {
  const PostComposerScreen({super.key, this.initialSource});

  /// Optional routing source hint (e.g. 'profile', 'status'); currently used
  /// for analytics hooks only.
  final String? initialSource;

  @override
  State<PostComposerScreen> createState() => _PostComposerScreenState();
}

class _PostComposerScreenState extends State<PostComposerScreen> {
  final _picker = ImagePicker();
  final _caption = TextEditingController();

  /// Pending uploads as raw bytes + original names, in display order.
  final List<_DraftImage> _images = [];
  String _visibility = 'everyone';
  bool _posting = false;
  double _progress = 0; // 0..1 across uploads
  String? _error;
  /// Fingerprint of the submitted media set for duplicate-guard.
  String? _submittedFingerprint;
  bool _disposed = false;

  bool get _canPost =>
      !_posting && _images.isNotEmpty && _caption.text.trim().length <= 2200;

  @override
  void dispose() {
    _disposed = true;
    _caption.dispose();
    super.dispose();
  }

  String get _fingerprint =>
      _images.map((e) => '${e.name}:${e.bytes.length}:${e.bytes.hashCode}').join('|');

  Future<void> _pick() async {
    if (_posting) return;
    try {
      final files = await _picker.pickMultiImage(
        maxWidth: 1600,
        imageQuality: 85,
        limit: PostsApi.maxImagesPerPost - _images.length,
      );
      if (files.isEmpty) return;
      for (final f in files) {
        final bytes = await f.readAsBytes();
        _images.add(_DraftImage(bytes, f.name));
      }
      setState(() {
        _error = null;
      });
    } catch (e) {
      _snack(friendlyErrorMessage(e, fallback: 'Could not open that photo.'));
    }
  }

  void _remove(int index) {
    setState(() => _images.removeAt(index));
  }

  void _move(int from, int to) {
    if (from == to || from < 0 || to < 0 ||
        from >= _images.length || to >= _images.length) {
      return;
    }
    setState(() {
      final img = _images.removeAt(from);
      _images.insert(to, img);
    });
  }

  Future<void> _post() async {
    if (_canPost && _submittedFingerprint == _fingerprint) {
      _snack('This post is already being published.');
      return;
    }
    final validation = ComposerValidation.validate(
      imageCount: _images.length,
      caption: _caption.text,
    );
    if (validation != null) {
      setState(() => _error = validation);
      return;
    }
    if (!ConnectionMonitor.isOnline.value) {
      _snack("You're offline — connect to publish.");
      return;
    }
    setState(() {
      _posting = true;
      _error = null;
      _progress = 0;
    });
    try {
      // Upload each image, reporting aggregate progress.
      final uploaded = <PostMedia>[];
      for (var i = 0; i < _images.length; i++) {
        final img = _images[i];
        final path = await PostsApi.uploadPostImage(img.bytes, img.name);
        uploaded.add(PostMedia(
          path: path,
          width: null,
          height: null,
        ));
        if (!_disposed && mounted) {
          setState(() => _progress = (i + 1) / _images.length);
        }
      }
      final newId = await PostsApi.createPost(
        media: uploaded,
        caption: _caption.text.trim().isEmpty ? null : _caption.text.trim(),
        visibility: _visibility,
      );
      if (!mounted || _disposed) return;
      _submittedFingerprint = _fingerprint;
      Navigator.of(context).pop(newId);
    } catch (e) {
      if (!mounted || _disposed) return;
      setState(() {
        _error = friendlyErrorMessage(e,
            fallback: "Couldn't publish. Your photos are still here — try again.");
        _posting = false;
      });
    }
  }

  void _snack(String msg) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('New post'),
        actions: [
          if (_posting)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          TextButton(
            onPressed: _canPost ? _post : null,
            child: _posting
                ? const Text('Publishing…')
                : const Text('Share', style: TextStyle(fontWeight: FontWeight.w700)),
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
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  if (_images.isNotEmpty) ...[
                    _ImageGrid(
                      images: _images,
                      onAdd: _pick,
                      onRemove: _remove,
                      onMove: _move,
                      posting: _posting,
                    ),
                    const SizedBox(height: 12),
                  ] else
                    _EmptyPhotos(onTap: _pick),
                  TextField(
                    controller: _caption,
                    maxLines: 5,
                    maxLength: 2200,
                    decoration: const InputDecoration(
                      hintText: 'Write a caption…',
                      border: InputBorder.none,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 8),
                  _VisibilityPicker(
                    value: _visibility,
                    onChanged: (v) => setState(() => _visibility = v),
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

/// Pure composer validation, kept out of widgets so it can be unit-tested.
abstract final class ComposerValidation {
  /// Returns an error message when the composer input is invalid, else null.
  @visibleForTesting
  static String? validate({
    required int imageCount,
    required String caption,
  }) {
    if (imageCount <= 0) return 'Add at least one photo.';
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

class _ImageGrid extends StatelessWidget {
  const _ImageGrid({
    required this.images,
    required this.onAdd,
    required this.onRemove,
    required this.onMove,
    required this.posting,
  });

  final List<_DraftImage> images;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;
  final void Function(int, int) onMove;
  final bool posting;

  @override
  Widget build(BuildContext context) {
    final showAdd = !posting && images.length < PostsApi.maxImagesPerPost;
    return ReorderableListView.builder(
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
                if (!posting)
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
            ),
          ),
        );
      },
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
          color: Theme.of(context).colorScheme.surfaceContainerHighest
              .withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: PostsTokens.hairline(context)),
        ),
        child: const Center(
          child: Icon(Icons.add_a_photo_outlined),
        ),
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
  const _VisibilityPicker({required this.value, required this.onChanged});

  final String value;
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
          onChanged: (v) => v != null ? onChanged(v) : null,
          items: const [
            DropdownMenuItem(value: 'everyone', child: Text('Everyone')),
            DropdownMenuItem(value: 'followers', child: Text('Followers')),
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
            TextButton(
              onPressed: onRetry,
              child: const Text('Retry'),
            ),
        ],
      ),
    );
  }
}
