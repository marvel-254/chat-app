import 'package:flutter_test/flutter_test.dart';

import 'package:bro_chat/admin/services/ai_admin_service.dart';

void main() {
  test('status request maps only safe provider metadata', () async {
    final requests = <(String, Map<String, dynamic>)>[];
    final service = AiAdminService(
      invoker: (name, body) async {
        requests.add((name, body));
        return {
          'provider': {
            'name': 'inference.dahl.global',
            'configured': true,
            'activeVersion': 2,
            'rotatedAt': '2026-11-29T18:00:00.000Z',
            'connectivity': 'not_checked',
            'secret': 'never-returned-fixture',
          },
          'rotationHistory': [
            {
              'version': 2,
              'rotatedAt': '2026-11-29T18:00:00.000Z',
              'secret': 'never-returned-fixture',
            },
          ],
          'metrics': {
            'periodDays': 7,
            'requests': 10,
            'successes': 8,
            'errors': 1,
            'limitHits': 1,
          },
        };
      },
    );

    final status = await service.loadStatus();

    expect(requests, hasLength(1));
    expect(requests.single.$1, 'ai-admin');
    expect(requests.single.$2, {'action': 'status'});
    expect(status.configured, isTrue);
    expect(status.activeVersion, 2);
    expect(status.connectivity, 'not_checked');
    expect(status.rotationHistory.single.version, 2);
    expect(status.metrics.periodDays, 7);
    expect(status.metrics.requests, 10);
    expect(status.metrics.errors, 1);
  });

  test('rotation sends the key once and only parses returned metadata',
      () async {
    final requests = <(String, Map<String, dynamic>)>[];
    const key = 'fixture-provider-key-never-returned';
    final service = AiAdminService(
      invoker: (name, body) async {
        requests.add((name, body));
        return {
          'rotated': true,
          'version': 3,
          'rotatedAt': '2026-11-29T18:01:00.000Z',
          'providerKey': key,
        };
      },
    );

    final result = await service.rotateProviderKey(key);

    expect(requests, hasLength(1));
    expect(requests.single.$1, 'ai-admin');
    expect(requests.single.$2, {'action': 'rotate', 'providerKey': key});
    expect(result.version, 3);
    expect(result.rotatedAt, DateTime.parse('2026-11-29T18:01:00.000Z'));
  });

  test('invalid status and rotation metadata fail closed', () async {
    final service = AiAdminService(invoker: (_, __) async => {});

    await expectLater(service.loadStatus(), throwsFormatException);
    await expectLater(service.rotateProviderKey('a valid fixture key'),
        throwsFormatException);
  });
}
