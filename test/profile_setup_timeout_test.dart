import 'dart:async';

import 'package:bro_chat/models/profile.dart';
import 'package:bro_chat/screens/auth/profile_setup_screen.dart';
import 'package:bro_chat/services/profile_setup.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a stalled profile lookup shows a retryable error',
      (tester) async {
    final pendingProfile = Completer<Profile?>();
    await tester.pumpWidget(MaterialApp(
      home: ProfileSetupScreen(
        userId: 'user-1',
        loadProfile: (_) => pendingProfile.future,
      ),
    ));
    await tester.pump();

    await tester.pump(profileSetupRequestTimeout +
        const Duration(milliseconds: 1));

    expect(find.text('Try again'), findsOneWidget);
    expect(find.textContaining('taking too long'), findsOneWidget);

    // A late response must not revive the loading state or throw after the
    // timeout has already rendered the error surface.
    pendingProfile.complete(null);
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
