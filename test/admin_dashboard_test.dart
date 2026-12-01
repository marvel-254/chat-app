import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bro_chat/admin/admin_dashboard_screen.dart';
import 'package:bro_chat/admin/services/ai_admin_service.dart';

const _fixtureKey = 'fixture-provider-key-never-shown';
const _rotatedAt = '2026-11-29T18:00:00.000Z';

Map<String, dynamic> _status({int version = 2}) => {
      'provider': {
        'name': 'inference.dahl.global',
        'configured': true,
        'activeVersion': version,
        'rotatedAt': _rotatedAt,
        'connectivity': 'not_checked',
        'providerKey': _fixtureKey,
      },
      'rotationHistory': [
        {
          'version': version,
          'rotatedAt': _rotatedAt,
          'providerKey': _fixtureKey
        },
      ],
      'metrics': {
        'periodDays': 7,
        'requests': 12,
        'successes': 10,
        'errors': 1,
        'limitHits': 1,
      },
    };

Widget _app(AiAdminService service, {bool canRotate = true}) => MaterialApp(
      home: AdminDashboardScreen(
        service: service,
        canRotate: canRotate,
        operatorEmail: 'operator@example.com',
        onSignOut: () {},
      ),
    );

void main() {
  testWidgets('shows a loading state while system status is pending', (
    tester,
  ) async {
    final completer = Completer<Map<String, dynamic>>();
    final service = AiAdminService(invoker: (_, __) => completer.future);

    await tester.pumpWidget(_app(service));
    expect(find.text('Loading system status'), findsOneWidget);

    completer.complete(_status());
    await tester.pumpAndSettle();
    expect(find.text('Credential configuration'), findsOneWidget);
  });

  testWidgets(
      'authorization failure hides credential actions and provides retry', (
    tester,
  ) async {
    var rotations = 0;
    final service = AiAdminService(
      invoker: (_, __) async {
        rotations++;
        throw StateError('denied');
      },
    );

    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();

    expect(find.text('Admin status unavailable'), findsOneWidget);
    expect(find.textContaining('not be provisioned as an operator'),
        findsOneWidget);
    expect(find.byKey(const Key('admin-provider-key-field')), findsNothing);
    expect(rotations, 1);
  });

  testWidgets(
      'successful rotation confirms, clears the key, and never displays it', (
    tester,
  ) async {
    var statusCalls = 0;
    String? submittedKey;
    final service = AiAdminService(
      invoker: (_, body) async {
        if (body['action'] == 'status') {
          statusCalls++;
          return _status(version: statusCalls == 1 ? 2 : 3);
        }
        submittedKey = body['providerKey'] as String?;
        return {
          'rotated': true,
          'version': 3,
          'rotatedAt': '2026-11-29T18:01:00.000Z',
          'providerKey': _fixtureKey,
        };
      },
    );

    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();
    expect(find.text('Usage, last 7 days'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text(_fixtureKey), findsNothing);
    final field = find.byKey(const Key('admin-provider-key-field'));
    expect(field, findsOneWidget);
    await tester.enterText(field, _fixtureKey);
    final reviewButton = find.text('Review key rotation');
    await tester.ensureVisible(reviewButton);
    await tester.pumpAndSettle();
    await tester.tap(reviewButton);
    await tester.pumpAndSettle();
    expect(find.text('Replace the active provider key?'), findsOneWidget);
    await tester.tap(find.text('Replace key'));
    await tester.pumpAndSettle();

    expect(submittedKey, _fixtureKey);
    expect(find.textContaining('Version 3 is active'), findsOneWidget);
    expect(find.text(_fixtureKey), findsNothing);
    expect(tester.widget<TextFormField>(field).controller!.text, isEmpty);
    expect(statusCalls, 2);
  });

  testWidgets('rotation form is hidden until an AAL2 session is present', (
    tester,
  ) async {
    final service = AiAdminService(invoker: (_, __) async => _status());

    await tester.pumpWidget(_app(service, canRotate: false));
    await tester.pumpAndSettle();

    expect(find.textContaining('requires an AAL2 session'), findsOneWidget);
    expect(find.byKey(const Key('admin-provider-key-field')), findsNothing);
  });

  testWidgets('status panels fit a small phone viewport', (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = AiAdminService(invoker: (_, __) async => _status());

    await tester.pumpWidget(_app(service, canRotate: false));
    await tester.pumpAndSettle();

    expect(find.text('Credential configuration'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
