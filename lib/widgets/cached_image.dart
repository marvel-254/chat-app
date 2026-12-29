import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart';
import 'package:flutter/material.dart';

/// Returns a disk- and memory-cached image provider for remote images.
///
/// Prefer this over [NetworkImage] so web/mobile surfaces reuse decoded
/// bitmaps and avoid refetching on every rebuild.
ImageProvider cachedImageProvider(
  String url, {
  int? maxWidth,
  int? maxHeight,
  String? cacheKey,
}) {
  return CachedNetworkImageProvider(
    url,
    maxWidth: maxWidth,
    maxHeight: maxHeight,
    cacheKey: cacheKey,
    // HtmlImage bypasses the package cache manager on web. HttpGet downloads
    // and decodes bytes so failed entries can be evicted and retried.
    imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
  );
}

/// Remote image with placeholder, error state, decode-size limits, and cache.
///
/// `memCacheWidth`/`memCacheHeight` default to the laid-out size multiplied by
/// the device pixel ratio, keeping decoded images small on low-end devices.
class CachedImage extends StatelessWidget {
  const CachedImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.memCacheWidth,
    this.memCacheHeight,
    this.maxWidthDiskCache,
    this.maxHeightDiskCache,
    this.placeholder,
    this.errorWidget,
    this.fadeInDuration = const Duration(milliseconds: 160),
    this.fadeOutDuration = const Duration(milliseconds: 120),
    this.alignment = Alignment.center,
    this.color,
    this.colorBlendMode,
    this.filterQuality = FilterQuality.medium,
    this.cacheKey,
    this.semanticLabel,
    this.excludeFromSemantics = false,
  });

  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final int? memCacheWidth;
  final int? memCacheHeight;
  final int? maxWidthDiskCache;
  final int? maxHeightDiskCache;
  final Widget? placeholder;
  final Widget? errorWidget;
  final Duration fadeInDuration;
  final Duration fadeOutDuration;
  final Alignment alignment;
  final Color? color;
  final BlendMode? colorBlendMode;
  final FilterQuality filterQuality;
  final String? cacheKey;

  /// Screen-reader label announced for the loaded image.
  final String? semanticLabel;

  /// Marks the image as decorative so screen readers skip it.
  final bool excludeFromSemantics;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1.0;
    final cacheW = memCacheWidth ??
        (width == null ? maxWidthDiskCache : (width! * dpr).round());
    final cacheH = memCacheHeight ??
        (height == null ? maxHeightDiskCache : (height! * dpr).round());
    final scheme = Theme.of(context).colorScheme;

    final image = CachedNetworkImage(
      imageUrl: url,
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      memCacheWidth: cacheW,
      memCacheHeight: cacheH,
      maxWidthDiskCache: maxWidthDiskCache ?? cacheW,
      maxHeightDiskCache: maxHeightDiskCache ?? cacheH,
      placeholder: (_, __) =>
          placeholder ??
          ColoredBox(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
          ),
      errorWidget: (_, __, ___) =>
          errorWidget ??
          Center(
            child: Icon(
              Icons.broken_image_outlined,
              color: scheme.onSurfaceVariant,
              size: width == null || width! < 48 ? 20 : 28,
            ),
          ),
      fadeInDuration: fadeInDuration,
      fadeOutDuration: fadeOutDuration,
      filterQuality: filterQuality,
      color: color,
      colorBlendMode: colorBlendMode,
      cacheKey: cacheKey,
      // Use the byte/cache loader on web instead of HtmlImage, which bypasses
      // this package's cache manager and can leave a blank image after errors.
      imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
    );
    if (excludeFromSemantics) {
      return ExcludeSemantics(child: image);
    }
    if (semanticLabel != null) {
      return Semantics(
        image: true,
        label: semanticLabel,
        child: image,
      );
    }
    return image;
  }
}
