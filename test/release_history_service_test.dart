import 'dart:convert';

import 'package:bro_chat/services/updates/release_history_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('returns only published stable releases in GitHub order', () async {
    final service = ReleaseHistoryService(
      client: MockClient((request) async {
        expect(request.url.path, '/repos/marvel-254/chat-app/releases');
        expect(request.url.queryParameters['per_page'], '10');
        return http.Response(
          jsonEncode([
            {
              'tag_name': 'v1.4.0',
              'name': 'Version 1.4.0',
              'body': 'Latest changes',
              'published_at': '2026-12-01T10:00:00Z',
              'html_url':
                  'https://github.com/marvel-254/chat-app/releases/tag/v1.4.0',
              'draft': false,
              'prerelease': false,
            },
            {'tag_name': 'v1.5.0', 'draft': true, 'prerelease': false},
            {'tag_name': 'v1.4.1-rc.1', 'draft': false, 'prerelease': true},
          ]),
          200,
        );
      }),
    );

    final releases = await service.fetchReleases();

    expect(releases, hasLength(1));
    expect(releases.single.tag, 'v1.4.0');
    expect(releases.single.name, 'Version 1.4.0');
    expect(releases.single.notes, 'Latest changes');
    expect(
      releases.single.publishedAt,
      DateTime.parse('2026-12-01T10:00:00Z'),
    );
  });

  test('returns an empty list when there are no published releases', () async {
    final service = ReleaseHistoryService(
      client: MockClient((_) async => http.Response('[]', 200)),
    );

    expect(await service.fetchReleases(), isEmpty);
  });

  test('reports GitHub request failures', () async {
    final service = ReleaseHistoryService(
      client: MockClient((_) async => http.Response('unavailable', 503)),
    );

    await expectLater(service.fetchReleases(), throwsA(isA<StateError>()));
  });
}
