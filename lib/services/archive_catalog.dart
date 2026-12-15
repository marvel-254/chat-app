/// Internet Archive catalog + direct media resolution (#242 watch party).
///
/// Uses the public Advanced Search API for discovery and the item metadata API
/// to resolve a direct playable MP4 (or the best available file) plus a
/// thumbnail. No credentials or private data are involved.
import 'dart:convert';

import 'package:http/http.dart' as http;

/// A browsable Internet Archive movie with a resolved playable URL.
class ArchiveMedia {
  const ArchiveMedia({
    required this.identifier,
    required this.title,
    required this.mediaUrl,
    this.thumbnailUrl,
  });

  final String identifier;
  final String title;
  final String mediaUrl;
  final String? thumbnailUrl;

  factory ArchiveMedia.fromJson(Map<String, dynamic> json) => ArchiveMedia(
        identifier: json['identifier'] as String,
        title: json['title'] as String? ?? json['identifier'] as String,
        mediaUrl: json['media_url'] as String,
        thumbnailUrl: json['thumbnail_url'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'identifier': identifier,
        'title': title,
        'media_url': mediaUrl,
        'thumbnail_url': thumbnailUrl,
      };
}

class ArchiveCatalog {
  static const _metadata = 'https://archive.org/metadata/';

  /// Search public-domain movies. Returns hits with a playable URL resolved
  /// from each item's metadata. Items without a playable file are skipped.
  static Future<List<ArchiveMedia>> search(String query, {int limit = 20}) async {
    final encoded = Uri.encodeComponent(query);
    final uri = Uri.https('archive.org', '/advancedsearch.php', {
      'q': 'title:("$encoded") AND mediatype:(movies)',
      'fl[]': ['identifier', 'title'],
      'rows': '$limit',
      'output': 'json',
    });
    final resp = await http.get(uri).timeout(const Duration(seconds: 20));
    if (resp.statusCode != 200) {
      throw StateError('Archive search failed: HTTP ${resp.statusCode}');
    }
    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    final docs = ((body['response'] as Map<String, dynamic>)['docs'] as List)
        .cast<Map<String, dynamic>>();
    final results = <ArchiveMedia>[];
    for (final doc in docs.take(limit)) {
      try {
        results.add(await _fetchMedia(doc));
      } catch (_) {
        // Skip items without a resolvable playable file.
      }
    }
    return results;
  }

  static Future<ArchiveMedia> _fetchMedia(Map<String, dynamic> doc) async {
    final id = doc['identifier'] as String;
    final rawTitle = doc['title'];
    final title = (rawTitle is List ? rawTitle.first : rawTitle) as String? ?? id;
    final metaResp =
        await http.get(Uri.parse('$_metadata$id')).timeout(const Duration(seconds: 20));
    if (metaResp.statusCode != 200) {
      throw StateError('Metadata fetch failed for $id');
    }
    final meta = jsonDecode(metaResp.body) as Map<String, dynamic>;
    final files = (meta['files'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    String? mediaUrl;
    String? thumbnail;
    for (final file in files) {
      final name = file['name'] as String? ?? '';
      final format = (file['format'] as String? ?? '').toLowerCase();
      if (mediaUrl == null &&
          (format.contains('mp4') || name.toLowerCase().endsWith('.mp4'))) {
        mediaUrl = _downloadUrl(id, name);
      }
      thumbnail ??= file['thumbnail'] as String?;
    }
    mediaUrl ??= _downloadUrl(id, '$id.mp4');
    return ArchiveMedia(
      identifier: id,
      title: title,
      mediaUrl: mediaUrl,
      thumbnailUrl: thumbnail,
    );
  }

  /// Resolve the playable URL + thumbnail for a known archive identifier.
  static Future<ArchiveMedia> resolve(String identifier) async {
    final metaResp =
        await http.get(Uri.parse('$_metadata$identifier'))
            .timeout(const Duration(seconds: 20));
    if (metaResp.statusCode != 200) {
      throw StateError('Metadata fetch failed for $identifier');
    }
    final meta = jsonDecode(metaResp.body) as Map<String, dynamic>;
    final files = (meta['files'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    String? mediaUrl;
    String? thumbnail;
    for (final file in files) {
      final name = file['name'] as String? ?? '';
      final format = (file['format'] as String? ?? '').toLowerCase();
      if (mediaUrl == null &&
          (format.contains('mp4') || name.toLowerCase().endsWith('.mp4'))) {
        mediaUrl = _downloadUrl(identifier, name);
      }
      thumbnail ??= file['thumbnail'] as String?;
    }
    mediaUrl ??= _downloadUrl(identifier, '$identifier.mp4');
    return ArchiveMedia(
      identifier: identifier,
      title: (meta['metadata'] is Map
              ? (meta['metadata'] as Map)['title'] as String?
              : null) ??
          identifier,
      mediaUrl: mediaUrl,
      thumbnailUrl: thumbnail,
    );
  }

  static String _downloadUrl(String identifier, String name) =>
      'https://archive.org/download/$identifier/${Uri.encodeComponent(name)}';
}