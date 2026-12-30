import 'package:flutter/material.dart';

import '../../models/post.dart';
import '../../navigation/swipe_navigation_coordinator.dart';
import '../../services/private_media_cache.dart';
import '../../widgets/cached_image.dart';
import '../posts_theme.dart';
import 'reactions/reaction_burst.dart';

/// Swipeable, lazy image carousel for a post's media with:
///  - page dots for multi-image posts
///  - double-tap → Love (with burst)
///  - single tap → detail / full-screen (delegated via [onTap])
///  - `CachedImage` decode-size caps so feed rows render small variants
///
/// The carousel owns a [PageController]; the parent must create/destroy this
/// widget with the list item so controllers don't leak or fight.
class PostMediaCarousel extends StatefulWidget {
  const PostMediaCarousel({
    super.key,
    required this.postId,
    required this.media,
    required this.displayUrls,
    this.failed = false,
    this.failedIndexes = const <int>{},
    this.aspectTarget,
    this.height,
    this.onDoubleTapLove,
    this.onTap,
    this.semanticBase,
    this.cacheAccountId,
    this.cacheVariant = 'thumb',
  });

  final String postId;
  final List<PostMedia> media;
  final List<String?> displayUrls;

  /// True when media resolution definitively failed (vs still loading). When
  /// set, the placeholder is a distinct "image unavailable" tile instead of a
  /// transient skeleton, so a broken post is never mistaken for a slow one.
  final bool failed;

  /// Indexes whose signed URL could not be resolved. Other images remain
  /// usable when only part of a carousel fails.
  final Set<int> failedIndexes;

  /// Preferred aspect ratio (width/height) for the carousel box when no
  /// intrinsic size is known. Defaults to the posts portrait target.
  final double? aspectTarget;

  /// Fixed height (overrides [aspectTarget]). Used by detail/desktop layouts
  /// that define the media region themselves.
  final double? height;

  /// Called on double-tap (Love intent). May be null to disable.
  final VoidCallback? onDoubleTapLove;
  final VoidCallback? onTap;
  final String? semanticBase;

  /// Account namespace for private-media caching. Null preserves the legacy
  /// URL-keyed behavior for callers that do not have an authenticated user.
  final String? cacheAccountId;

  /// `thumb` or `full`; kept separate so transformed and original bytes never
  /// share a cache entry.
  final String cacheVariant;

  @override
  State<PostMediaCarousel> createState() => _PostMediaCarouselState();
}

class _PostMediaCarouselState extends State<PostMediaCarousel>
    with SingleTickerProviderStateMixin {
  late final PageController _controller;
  int _index = 0;

  AnimationController? _burstController;

  bool get _multi => widget.media.length > 1;

  double get _aspectRatio {
    if (widget.aspectTarget != null) return widget.aspectTarget!;
    if (widget.media.length == 1) {
      final media = widget.media.single;
      if (media.width != null && media.height != null &&
          media.width! > 0 && media.height! > 0) {
        return (media.width! / media.height!).clamp(0.5, 2.0).toDouble();
      }
    }
    return PostsTokens.carouselAspectTarget;
  }

  @override
  void initState() {
    super.initState();
    _controller = PageController(viewportFraction: _multi ? 0.92 : 1.0);
  }

  @override
  void didUpdateWidget(covariant PostMediaCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.postId != widget.postId) {
      _index = 0;
    } else if (_index >= widget.media.length) {
      _index = widget.media.isEmpty ? 0 : widget.media.length - 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _burstController?.dispose();
    super.dispose();
  }

  /// Double-tap Love: burst on the tapped page + notify parent.
  void _love(int page) {
    widget.onDoubleTapLove?.call();
    _burstController?.dispose();
    final controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 720),
    );
    _burstController = controller;
    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() {});
      }
    });
    controller.forward();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.media.length;
    if (n == 0) return const SizedBox.shrink();

    final child = Stack(
      fit: StackFit.passthrough,
      children: [
        AspectRatio(
          aspectRatio: _aspectRatio,
          child: PageView.builder(
            controller: _controller,
            itemCount: n,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, i) {
                  final url = i < widget.displayUrls.length
                    ? widget.displayUrls[i]
                    : null;
                return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onTap,
                onDoubleTap: widget.onDoubleTapLove == null
                    ? null
                    : () => _love(i),
                child: url != null && url.isNotEmpty
                    ? CachedImage(
                        url: url,
                        fit: BoxFit.cover,
                        maxWidthDiskCache: 720,
                        cacheKey: privateMediaCacheKey(
                          accountId: widget.cacheAccountId,
                          bucket: 'post-media',
                          objectPath: widget.media[i].path,
                          variant: widget.cacheVariant,
                        ),
                        semanticLabel:
                            '${widget.semanticBase ?? 'Post'} image ${i + 1} of $n',
                      )
                    : widget.failed || widget.failedIndexes.contains(i)
                        ? const _MediaUnavailable()
                        : const _MediaSkeleton(),
              );
            },
          ),
        ),
        if (_multi)
          Positioned(
            bottom: 10,
            left: 0,
            right: 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < n; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _index ? 16.0 : 6.0,
                    height: 6.0,
                    decoration: BoxDecoration(
                      color: i == _index
                          ? PostsTokens.accent(context)
                          : Colors.white.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
              ],
            ),
          ),
        if (_burstController != null)
          Positioned.fill(
            child: IgnorePointer(
              child: ReactionBurst(
                controller: _burstController!,
                emoji: '❤️',
                count: 7,
              ),
            ),
          ),
      ],
    );
    return SwipeNavigationExclusion(child: widget.height != null
        ? SizedBox(height: widget.height, child: child)
        : child);
  }
}

/// Loading placeholder for a post image while its signed URL resolves.
class _MediaSkeleton extends StatelessWidget {
  const _MediaSkeleton();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context)
          .colorScheme
          .surfaceContainerHighest
          .withValues(alpha: 0.5),
      child: const Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }
}

/// Distinct placeholder for media that definitively failed to resolve, so a
/// broken post is not visually confused with one that is still loading.
class _MediaUnavailable extends StatelessWidget {
  const _MediaUnavailable();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Center(
        child: Icon(Icons.broken_image_outlined,
            size: 32, semanticLabel: 'Image unavailable'),
      ),
    );
  }
}
