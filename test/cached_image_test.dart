import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bro_chat/widgets/cached_image.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart';
import 'package:file/memory.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';

final _png = Uint8List.fromList(base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
  'YAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  tearDown(() {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  test('the shared provider selects the byte loader', () {
    final provider = cachedImageProvider('https://example.com/image.png')
        as CachedNetworkImageProvider;

    expect(
      provider.imageRenderMethodForWeb,
      ImageRenderMethodForWeb.HttpGet,
    );
  });

  testWidgets('CachedNetworkImage renders a real PNG through HttpGet',
      (tester) async {
    final cache = _MemoryCacheManager();
    const url = 'https://example.com/post.png?token=valid';
    cache.network[url] = _png;

    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 2,
            height: 2,
            child: CachedNetworkImage(
              imageUrl: url,
              cacheManager: cache,
              imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
              fadeInDuration: Duration.zero,
              fadeOutDuration: Duration.zero,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
    expect(find.byType(Image), findsWidgets);
    expect(cache.downloads, 1);
    expect(cache.removedKeys, isEmpty);
  });

  test('a corrupt cached image reports a decode error instead of pixels',
      () async {
    final cache = _MemoryCacheManager();
    const url = 'https://example.com/status.png?token=valid';
    cache.cached[url] = Uint8List.fromList([1, 2, 3, 4]);
    cache.network[url] = _png;
    final provider = _provider(url, cache);

    await expectLater(
      _resolveImage(provider),
      throwsA(isA<Object>()),
    );

    if (kIsWeb) {
      expect(cache.removedKeys, contains(url));
    } else {
      // The native loader reports the error; the web loader additionally
      // removes the broken entry before allowing a retry.
      expect(cache.removedKeys, isEmpty);
    }
  });

  test('an expired signed URL fails and a fresh URL can render', () async {
    final cache = _MemoryCacheManager();
    const expiredUrl = 'https://example.com/status.png?token=expired';
    const freshUrl = 'https://example.com/status.png?token=fresh';
    cache.network[freshUrl] = _png;

    await expectLater(
      _resolveImage(_provider(expiredUrl, cache)),
      throwsA(isA<Object>()),
    );

    final image = await _resolveImage(_provider(freshUrl, cache));
    expect(image.image.width, 1);
    expect(image.image.height, 1);
    image.image.dispose();
    // One attempt for the expired URL and one for the fresh URL.
    expect(cache.downloads, 2);
  });

  test('the same object reuses its cached bytes', () async {
    final cache = _MemoryCacheManager();
    const url = 'https://example.com/post.png?token=valid';
    cache.network[url] = _png;

    final first = await _resolveImage(_provider(url, cache));
    expect(first.image.width, 1);
    first.image.dispose();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();

    final second = await _resolveImage(_provider(url, cache));
    second.image.dispose();

    expect(cache.downloads, 1);
    expect(cache.cacheHits, 1);
  });

  test('web evicts a corrupt entry and retries with valid bytes', () async {
    final cache = _MemoryCacheManager();
    const url = 'https://example.com/status.png?token=valid';
    cache.cached[url] = Uint8List.fromList([1, 2, 3, 4]);
    cache.network[url] = _png;

    await expectLater(
      _resolveImage(_provider(url, cache)),
      throwsA(isA<Object>()),
    );
    expect(cache.removedKeys, contains(url));
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();

    final image = await _resolveImage(_provider(url, cache));
    image.image.dispose();
    expect(cache.downloads, 1);
  }, skip: !kIsWeb);
}

CachedNetworkImageProvider _provider(String url, BaseCacheManager cache) {
  return CachedNetworkImageProvider(
    url,
    cacheManager: cache,
    imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
  );
}

Future<ImageInfo> _resolveImage(CachedNetworkImageProvider provider) {
  final result = Completer<ImageInfo>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (image, synchronousCall) {
      if (result.isCompleted) return;
      stream.removeListener(listener);
      result.complete(image);
    },
    onError: (Object error, StackTrace? stackTrace) {
      if (result.isCompleted) return;
      stream.removeListener(listener);
      result.completeError(error, stackTrace);
    },
  );
  stream.addListener(listener);
  return result.future.timeout(const Duration(seconds: 10));
}

/// A minimal real-file cache double. Only the stream and removal operations
/// used by CachedNetworkImageProvider are implemented; other interface calls
/// fail loudly if the test accidentally relies on them.
class _MemoryCacheManager implements BaseCacheManager {
  final cached = <String, Uint8List>{};
  final network = <String, Uint8List>{};
  final removedKeys = <String>[];
  int downloads = 0;
  int cacheHits = 0;
  int _fileId = 0;

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) async* {
    final cacheKey = key ?? url;
    final existing = cached[cacheKey];
    if (existing != null) {
      cacheHits++;
      yield await _fileInfo(existing, url, FileSource.Cache);
      return;
    }

    downloads++;
    final bytes = network[cacheKey];
    if (bytes == null) throw StateError('No fake network bytes for $cacheKey');
    cached[cacheKey] = bytes;
    yield await _fileInfo(bytes, url, FileSource.Online);
  }

  Future<FileInfo> _fileInfo(
    Uint8List bytes,
    String url,
    FileSource source,
  ) async {
    final file = MemoryFileSystem().file('/cached-image-${_fileId++}');
    await file.writeAsBytes(bytes, flush: true);
    return FileInfo(
      file,
      source,
      DateTime.now().add(const Duration(hours: 1)),
      url,
    );
  }

  @override
  Future<void> removeFile(String key) async {
    removedKeys.add(key);
    cached.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
