import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/app_release.dart';

class ReleaseHistoryService {
  ReleaseHistoryService({http.Client? client}) : _client = client;

  static const _releasesUrl =
      'https://api.github.com/repos/marvel-254/chat-app/releases?per_page=10';
  static const _headers = {
    'Accept': 'application/vnd.github+json',
    'User-Agent': 'BRO-chat-app',
  };

  final http.Client? _client;

  Future<List<AppRelease>> fetchReleases() async {
    final uri = Uri.parse(_releasesUrl);
    final response = await (_client?.get(uri, headers: _headers) ??
            http.get(uri, headers: _headers))
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw StateError('GitHub Releases returned HTTP ${response.statusCode}.');
    }

    final payload = jsonDecode(response.body);
    if (payload is! List) {
      throw const FormatException('GitHub Releases response was not a list.');
    }

    final releases = <AppRelease>[];
    for (final item in payload) {
      if (item is! Map<String, dynamic> ||
          item['draft'] == true ||
          item['prerelease'] == true) {
        continue;
      }
      releases.add(AppRelease.fromJson(item));
    }
    return releases;
  }
}
