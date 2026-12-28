import 'dart:async';

import 'package:bro_chat/screens/auth/startup_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('times out with a retryable surface and retries initialization',
      (tester) async {
    final firstAttempt = Completer<void>();
    var attempts = 0;
    var ready = false;

    await tester.pumpWidget(StartupGate(
      timeout: const Duration(milliseconds: 20),
      initialize: () {
        attempts += 1;
        return attempts == 1 ? firstAttempt.future : Future<void>.value();
      },
      onReady: () => ready = true,
    ));
    await tester.pump();

    expect(find.text('Getting everything ready'), findsOneWidget);
    expect(attempts, 1);

    await tester.pump(const Duration(milliseconds: 30));
    expect(find.text("We couldn't finish starting BRO"), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();

    expect(attempts, 2);
    expect(ready, isTrue);

    // Let the abandoned first request finish without leaving a pending
    // completer or allowing it to complete the new attempt.
    firstAttempt.complete();
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('hands off after successful initialization', (tester) async {
    var ready = false;
    await tester.pumpWidget(StartupGate(
      initialize: () => Future<void>.value(),
      onReady: () => ready = true,
    ));
    await tester.pump();
    await tester.pump();

    expect(ready, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
