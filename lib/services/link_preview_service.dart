import 'package:http/http.dart' as http;

/// LinkPreviewService fetches and caches meta tags from URLs for link preview unfurling.
///
/// Supports HTTP/HTTPS URLs only. Returns title, description, and preview image URL.
/// Caches results per user to avoid repeated network fetches.
class LinkPreviewService {
  LinkPreviewService._internal();
  static final LinkPreviewService _instance = LinkPreviewService._internal();
  static LinkPreviewService get instance => _instance;

  // Cache: url -> {title, description, image, expiresAt}
  final Map<String, _PreviewCacheEntry> _cache = {};
  final Map<String, String?> _cacheUserId = {};

  /// Fetch link preview for a URL
  Future<LinkPreview> fetch(String url, {String? userId}) async {
    // Return cached result if valid
    final cached = _cache[url];
    if (cached != null &&
        _cacheUserId[url] == userId &&
        DateTime.now().isBefore(cached.expiresAt)) {
      return cached.preview;
    }

    // Fetch meta tags
    LinkPreview result;
    try {
      final response = await _fetchUrl(url);
      if (response == null) {
        result = LinkPreview(title: '', description: '', imageUrl: '');
      } else {
        result = _extractMetaTags(response.body, url);
      }
    } catch (e) {
      result = LinkPreview(title: '', description: '', imageUrl: '');
    }

    // Cache result (24h TTL)
    _cache[url] = _PreviewCacheEntry(
      preview: result,
      expiresAt: DateTime.now().add(const Duration(hours: 24)),
    );
    _cacheUserId[url] = userId;

    return result;
  }

  Future<http.Response?> _fetchUrl(String url) async {
    try {
      final uri = Uri.parse(url);
      if (!['http', 'https'].contains(uri.scheme)) {
        return null;
      }
      final headers = {
        'User-Agent':
            'Mozilla/5.0 (compatible; BRO/1.0; +https://bro.omixsystems.store)',
      };
      final response = await http.get(uri, headers: headers);
      if (response.statusCode >= 200 && response.statusCode < 400) {
        return response;
      }
    } catch (e) {
      // ignore
    }
    return null;
  }

  LinkPreview _extractMetaTags(String html, String url) {
    final title = _extractTag(html, r'<title>(.*?)</title>') ?? '';
    final description = _extractTag(
      html,
      r"""<meta[^>]*name=["']description["'][^>]*content=["'](.*?)["']""",
      caseInsensitive: true,
    ) ??
        _extractTag(
          html,
          r"""<meta[^>]*property=["']og:description["'][^>]*content=["'](.*?)["']""",
          caseInsensitive: true,
        );
    final image = _extractTag(
      html,
      r"""<meta[^>]*property=["']og:image["'][^>]*content=["'](.*?)["']""",
      caseInsensitive: true,
    ) ??
        _extractTag(
          html,
          r"""<link[^>]*href=["'](.*?\.(?:png|jpe?g|gif|webp))["']""",
          caseInsensitive: true,
        ) ??
        '';

    return LinkPreview(
      title: _sanitizeText(title),
      description: _sanitizeText(description).isNotEmpty
          ? _sanitizeText(description)
          : _sanitizeText(title),
      imageUrl: _validateImageUrl(_sanitizeText(image), url),
    );
  }

  String? _extractTag(String html, String regex, {bool caseInsensitive = false}) {
    final regExp = RegExp(
      regex,
      caseSensitive: !caseInsensitive,
      multiLine: true,
    );
    final match = regExp.firstMatch(html);
    return match?.group(1)?.trim();
  }

  String _sanitizeText(String? text) {
    if (text == null || text.isEmpty) return '';
    return text
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll(RegExp(r'&[a-zA-Z]+;'), '')
        .trim();
  }

  String _validateImageUrl(String? imageUrl, String baseUrl) {
    if (imageUrl == null || imageUrl.isEmpty) return '';
    try {
      final uri = Uri.parse(imageUrl);
      if (uri.scheme == 'http' || uri.scheme == 'https') return imageUrl;
      // Relative URL - make absolute using the base URL
      final base = Uri.parse(baseUrl);
      return '${base.scheme}://${base.host}${base.path}/${uri.path}';
    } catch (_) {
      return '';
    }
  }
}

/// Preview data from a URL
class LinkPreview {
  final String title;
  final String description;
  final String imageUrl;

  LinkPreview({
    required this.title,
    required this.description,
    required this.imageUrl,
  });
}

/// Cache entry with expiration
class _PreviewCacheEntry {
  final LinkPreview preview;
  final DateTime expiresAt;

  _PreviewCacheEntry({
    required this.preview,
    required this.expiresAt,
  });
}